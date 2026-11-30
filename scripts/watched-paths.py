#!/usr/bin/env python3
"""Generate docs/watched-paths.md: every path AIDE or auditd watches (or
skips), in one table per layer (base, then each role), read from the rule
files in the repository.

Usage: scripts/watched-paths.py [--check]
  (none)    write docs/watched-paths.md
  --check   exit 1 if docs/watched-paths.md is not up to date (build.sh)
"""
import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "docs", "watched-paths.md")
AIDE_DIR = "etc/aide/aide.conf.d"
AUDIT_DIR = "etc/audit/rules.d"
VAPP_SEED = "platforms/vmware/rootfs/usr/local/sbin/vapp-seed"
AUDITD_STEP = "os/debian/steps/72-auditd.sh"

PERMS = {"w": "write", "a": "attributes", "x": "run", "r": "read"}


# --- rule files ---------------------------------------------------------

def rule_lines(path):
    """(rule line, comment) for each rule of a file. A comment block after a
    blank line describes its whole section; a block right after a rule
    describes the rules after it, up to the next comment."""
    section, sub, after_rule = [], None, False
    lines = path if isinstance(path, list) else open(path, encoding="utf-8")
    for line in lines:
        line = line.strip()
        if not line:
            section, sub, after_rule = [], None, False
            continue
        if line.startswith("#"):
            text = line.lstrip("# ").strip()
            if after_rule:
                sub, after_rule = [text], False
            elif sub is not None:
                sub.append(text)
            else:
                section.append(text)
            continue
        after_rule = True
        yield line, sub if sub is not None else section


# --- AIDE ---------------------------------------------------------------

def expand(regex):
    r"""Expand (a|b|c) groups (not optional) and an optional "\.?" into
    several regexes."""
    m = re.search(r"\((?!/\|\$\))([^()?]*\|[^()]*)\)(?!\?)", regex)
    if m:
        out = []
        for alt in m.group(1).split("|"):
            out += expand(regex[:m.start()] + alt + regex[m.end():])
        return out
    m = re.search(r"\\\.\?", regex)
    if m:
        return (expand(regex[:m.start()] + "\\." + regex[m.end():])
                + expand(regex[:m.start()] + regex[m.end():]))
    return [regex]


def human(regex):
    """AIDE regex -> readable path; a folder rule (covers what is below)
    ends in "/"."""
    p = regex
    if p.endswith("(/|$)"):
        p = p[:-len("(/|$)")] + "/"
    elif p.endswith("$"):
        p = p[:-1]
    elif not re.match(r"/usr/s?bin/[^/]+$", p):
        p += "/"                                # recursive rule: a folder
    p = p.replace("/home/[^/]+/", "/home/<admin>/")
    p = p.replace("[^/]+", "*").replace("[0-9]+", "N")
    p = re.sub(r"\[[^\]]*\][+*]", "*", p)      # sd[a-z]+[0-9]* -> sd*
    p = re.sub(r"\*+", "*", p)
    while re.search(r"\(([^()]*)\)\?", p):     # optional parts, inner first
        p = re.sub(r"\(([^()]*)\)\?", r"[\1]", p)
    p = p.replace("\\.", ".")
    return p


def aide_rules(path):
    """[(human path, kind, note)] of one AIDE rule file, in file order.
    kind: 'Full', 'no times', 'hash' (custom attributes) or 'skip'."""
    rules = []
    for line, comment in rule_lines(path):
        parts = line.split()
        regex = parts[0]
        attrs = parts[-1] if len(parts) > 1 else ""
        if regex.startswith("!"):
            kind = "skip"
            regex = regex[1:]
        elif attrs == "Full":
            kind = "Full"
        elif "sha" in attrs:
            kind = "hash"
        else:
            kind = "no times"
        for r in expand(regex):
            rules.append((human(r), kind, note_of(comment)))
    return rules


# --- auditd -------------------------------------------------------------

def audit_rules(path):
    """[(path, action, perms, key, logged_in_only, note)] of the path rules
    in one auditd rules file (b32 duplicates dropped)."""
    rules, seen = [], set()
    for line, comment in rule_lines(path):
        if not line.startswith("-a "):
            continue
        f = dict(re.findall(r"-F (\w+)([=!<>]+\S+)", line))
        target = f.get("path") or f.get("dir")
        if not target:
            continue
        target = target.lstrip("=")
        if f.get("dir"):
            target = target.rstrip("/") + "/"
        action = line.split()[1].split(",")[0]
        perm = f.get("perm", "").lstrip("=")
        key = f.get("key", "").lstrip("=")
        who = "auid" in f
        ident = (target, action, perm, key)
        if ident in seen:
            continue
        seen.add(ident)
        rules.append((target, action, perm, key, who, note_of(comment)))
    return rules


def admin_rules():
    """Watches vapp-seed writes at every boot for the admin account."""
    text = open(os.path.join(ROOT, VAPP_SEED), encoding="utf-8").read()
    m = re.search(r"SHELL_STARTUP_FILES\s*=\s*[\(\[]([^)\]]*)[\)\]]", text)
    files = re.findall(r"\"([^\"]+)\"", m.group(1)) if m else []
    note = "written at boot for the admin account (55-admin.rules)"
    rows = [("/home/<admin>/.ssh/", "always", "wa", "ssh-keys", False, note)]
    rows += [("/home/<admin>/" + f, "always", "wa", "shell-startup", False, note)
             for f in files]
    return rows


def generated_rules():
    """Rules the build writes from the image: setuid/setgid programs."""
    text = open(os.path.join(ROOT, AUDITD_STEP), encoding="utf-8").read()
    if "key=privileged" not in text:
        return []
    return [("<every setuid/setgid program>", "always", "x", "privileged", True,
             "found in the image at build time (31-privileged.rules), "
             "e.g. sudo, su, passwd, mount")]


# --- table --------------------------------------------------------------

def note_of(comment):
    """Short note from a comment block: its first sentence, without long
    asides in parentheses and without a leading "Role x:" or a header
    line ending in ":"."""
    lines = list(comment)
    while len(lines) > 1 and lines[0].endswith(":"):
        lines = lines[1:]
    text = " ".join(lines)
    text = re.sub(r"^Role \S+:\s*", "", text)
    out, depth, i = "", 0, 0
    while i < len(text):
        c = text[i]
        depth += (c == "(") - (c == ")")
        rest = text[i:i + 2]
        if depth == 0 and (rest in (". ", "; ") or text[i:i + 3] == " - "
                           or (rest == ": " and len(out) >= 15)):
            break
        out += c
        i += 1
    out = re.sub(r"\s*\([^()]{25,}\)", "", out).strip().rstrip(".,:")
    return out


def norm(p):
    """Row key: AIDE and auditd spell the same path differently."""
    return p.rstrip("/")


def aide_cell(kinds):
    if "skip" in kinds:
        return "✘ skipped"
    if "no times" in kinds and "Full" in kinds:
        return "✔ (folder itself: no times)"
    labels = {"Full": "✔", "hash": "✔ checksum", "no times": "✔ (no times)"}
    return ", ".join(dict.fromkeys(labels[k] for k in kinds))


def audit_cell(entries):
    cells = []
    for action, perm, key, who in entries:
        if action == "never":
            cells.append("✘ never")
            continue
        what = "/".join(PERMS[c] for c in perm if c in PERMS) or "all"
        cell = "`%s` (%s%s)" % (key, what, ", logged-in users" if who else "")
        cells.append(cell)
    return "<br>".join(dict.fromkeys(cells))


def collect(aide_files, audit_files, extra_audit=()):
    """Rows {key: row} of one layer's own rules."""
    rows = {}

    def row(path):
        r = rows.setdefault(norm(path), {"path": path, "aide": [], "audit": [],
                                         "note": ""})
        if path.endswith("/") and not r["path"].endswith("/"):
            r["path"] = path
        return r

    for f in aide_files:
        for p, kind, note in aide_rules(f):
            r = row(p)
            r["aide"].append(kind)
            r["note"] = r["note"] or note
    for rule in [r for f in audit_files for r in audit_rules(f)] + list(extra_audit):
        p, action, perm, key, who, note = rule
        r = row(p)
        r["audit"].append((action, perm, key, who))
        r["note"] = r["note"] or note
    return rows


def covering(key, rules, field):
    """Nearest folder rule above key that has field set, or None."""
    best = None
    for k, r in rules.items():
        if r[field] and r["path"].endswith("/") and k != key \
                and key.startswith(k + "/") and (best is None or len(k) > len(best)):
            best = k
    return best


def layer_table(rows, context):
    """Markdown rows; a path without its own rule shows the rule of the
    folder above it (from this layer or context, e.g. the base)."""
    if not rows:
        return []
    every = dict(context, **rows)
    lines = ["| Path | AIDE | auditd | Notes |", "|---|---|---|---|"]
    for k in sorted(rows, key=lambda s: s.lower()):
        r = rows[k]
        aide = aide_cell(r["aide"]) or r.get("aide_text", "")
        if not aide:
            up = covering(k, every, "aide")
            aide = ("%s (in `%s`)" % (aide_cell(every[up]["aide"]), every[up]["path"])
                    if up else "—")
        audit = audit_cell(r["audit"])
        if not audit:
            up = covering(k, every, "audit")
            audit = ("%s (in `%s`)" % (audit_cell(every[up]["audit"]), every[up]["path"])
                     if up else "—")
        lines.append("| `%s` | %s | %s | %s |" % (
            r["path"], aide, audit, r["note"].replace("|", "\\|")))
    return lines


def extra_snippets(script):
    """Rule files an add-on's install.sh writes with a heredoc
    (write_file /etc/aide/aide.conf.d/<name> ... <<'EOF'): {dest: lines}."""
    text = open(script, encoding="utf-8").read()
    return {dest: body.splitlines() for dest, body in re.findall(
        r"write_file (/etc/(?:aide/aide\.conf\.d|audit/rules\.d)/\S+) \S+ <<'EOF'\n(.*?)\nEOF",
        text, re.S)}


def rule_files(base, sub, pattern):
    return sorted(glob.glob(os.path.join(ROOT, base, "rootfs", sub, pattern)))


def generate():
    out = [
        "# Watched paths (AIDE and auditd)",
        "",
        "<!-- Generated by scripts/watched-paths.py from the rule files; do not",
        "edit by hand. The build fails when this page is out of date. -->",
        "",
        "Which files and folders [AIDE](integrity.md) checks for changes and",
        "[auditd](auditing.md) records changes to, in one table per layer: every",
        "template has the base rows, a role adds its own rows on top.",
        "",
        "- **AIDE**: ✔ checked daily (contents, owner, mode, …), *(no times)*:",
        "  the folder itself is checked without its times, files in it are",
        "  still checked one by one; ✘ skipped: not checked although inside a",
        "  checked folder. A folder rule covers everything below it.",
        "- **auditd**: the key to search with (`sudo ausearch -i -k <key>`) and",
        "  what is recorded: *write* / *attributes* changed, a program *run*;",
        "  *logged-in users*: only actions of people who logged in, not of",
        "  services. ✘ never: not recorded at all. A folder rule (ending in `/`)",
        "  covers everything below it.",
        "",
        "Debian's own AIDE rules for its packages (`/etc/aide/aide.conf.d/`,",
        "mostly log files) and auditd's rules on actions anywhere (`chmod`,",
        "mounts, clock changes, …; see [auditing.md](auditing.md)) are not",
        "listed. In a VM, `sudo watched <path>` shows exactly which AIDE and",
        "auditd rules apply to a path, and `sudo watched` lists all of them.",
        "",
        "## Base (every template)",
        "",
    ]
    base_dir = "os/debian"
    base = collect(rule_files(base_dir, AIDE_DIR, "*"),
                   rule_files(base_dir, AUDIT_DIR, "*.rules"),
                   admin_rules() + generated_rules())
    priv = base.get("<every setuid/setgid program>")
    if priv:
        priv["aide_text"] = "✔ those in `/usr/bin/`, `/usr/sbin/`"
    out += layer_table(base, {})
    for role_dir in sorted(glob.glob(os.path.join(ROOT, "roles", "*", "debian"))):
        role = os.path.basename(os.path.dirname(role_dir))
        rel = os.path.relpath(role_dir, ROOT)
        table = layer_table(collect(rule_files(rel, AIDE_DIR, "*"),
                                    rule_files(rel, AUDIT_DIR, "*.rules")), base)
        if table:
            out += ["", "## Role %s (adds)" % role, ""] + table
    for script in sorted(glob.glob(os.path.join(ROOT, "extras", "*", "debian",
                                                "install.sh"))):
        name = os.path.basename(os.path.dirname(os.path.dirname(script)))
        snippets = extra_snippets(script)
        table = layer_table(collect(
            [v for k, v in snippets.items() if "/aide/" in k],
            [v for k, v in snippets.items() if "/audit/" in k]), base)
        out += ["", "## Add-on %s (adds, after its install)" % name, "",
                "Post-deploy script, see [extras/%s.md](extras/%s.md)." % (name, name)]
        out += [""] + (table or ["No rules of its own: the base rows above apply."])
    return "\n".join(out) + "\n"


def main():
    text = generate()
    if sys.argv[1:] == ["--check"]:
        current = open(OUT, encoding="utf-8").read() if os.path.exists(OUT) else ""
        if current != text:
            sys.stderr.write("docs/watched-paths.md is out of date: run "
                             "scripts/watched-paths.py\n")
            return 1
        return 0
    if sys.argv[1:]:
        sys.stderr.write(__doc__)
        return 2
    with open(OUT, "w", encoding="utf-8") as f:
        f.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
