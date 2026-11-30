#!/bin/bash
# devops add-on: turns a deployed debian-13-docker VM into a desktop VM to
# work and orchestrate from. XFCE over RDP (xrdp), CLI tools, and a Python
# venv with crawl4ai for the admin. Docs: docs/extras/devops.md
#
# Usage, as the admin (the version is the tag in the URL):
#   curl -fsSLO https://raw.githubusercontent.com/zharfanug/ova-templates/vX.Y.Z/extras/devops/debian/install.sh
#   sudo bash install.sh
#
# Safe to run again: every step checks first; a rerun upgrades the venv
# packages and repairs the configuration. There is no uninstall: deploy a
# fresh VM or go back to a snapshot.
set -euo pipefail

LOG=/var/log/zn-devops-install.log
APT_PACKAGES=(
    # desktop, console login (LightDM) and RDP
    xfce4 xfce4-terminal thunar firefox-esr lightdm dbus-x11
    xrdp xorgxrdp
    # CLI tools
    git ansible jq rsync openssh-client
)

die() { echo "devops: $*" >&2; exit 1; }
step() { echo; echo "== $*"; }

# --- preconditions --------------------------------------------------------

[ "$(id -u)" -eq 0 ] || die "needs root: sudo bash $0"
ADMIN="${SUDO_USER:-}"
[ -n "$ADMIN" ] && [ "$ADMIN" != root ] \
    || die "run it as the admin with sudo (sudo bash $0), not as root directly"
template="$(sed -n 's/^ZN_TEMPLATE="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' /etc/zn-release 2>/dev/null || true)"
case "$template" in
    *-docker-*) ;;
    *) die "only for the debian-13-docker template (this VM: ${template:-unknown}, see /etc/zn-release)" ;;
esac
command -v docker >/dev/null || die "docker is not installed"
ADMIN_HOME="$(getent passwd "$ADMIN" | cut -d: -f6)"
[ -d "$ADMIN_HOME" ] || die "home of $ADMIN not found"

[ -f "$LOG" ] || install -m 0600 /dev/null "$LOG"
exec > >(tee -a "$LOG") 2>&1
echo "== devops install $(date -Is) on $(hostname -f) ($template), admin $ADMIN"

# Commands as the admin, in its home. /tmp is noexec: temporary files go to
# ~/.cache/tmp. No bytecode from root-run tools in the admin's venv.
as_admin() {
    (cd "$ADMIN_HOME" && runuser -u "$ADMIN" -- env -i \
        HOME="$ADMIN_HOME" USER="$ADMIN" LOGNAME="$ADMIN" LANG=C.UTF-8 \
        TMPDIR="$ADMIN_HOME/.cache/tmp" \
        PATH="$ADMIN_HOME/.venv/bin:$ADMIN_HOME/.local/bin:/usr/local/bin:/usr/bin:/bin" \
        "$@")
}

# ini_set <file> <section> <key> <value>: set key=value in [section]
# (replaces the line, else adds it after the section header). Prints
# "changed" when the file changed.
ini_set() {
    local file="$1" sec="$2" key="$3" val="$4" tmp
    tmp="$(mktemp "$file.XXXXXX")"
    awk -v sec="[$sec]" -v key="$key" -v val="$val" '
        function flush() { if (insec && !done) { print key "=" val; done = 1 } }
        /^\[/ { flush(); insec = ($0 == sec) }
        insec && $0 ~ "^[#;]?[ \t]*" key "[ \t]*=" {
            if (!done) { print key "=" val; done = 1 }
            next
        }
        { print }
        END { flush() }
    ' "$file" > "$tmp"
    if cmp -s "$file" "$tmp"; then
        rm -f "$tmp"
    else
        chmod --reference="$file" "$tmp"; chown --reference="$file" "$tmp"
        mv "$tmp" "$file"; echo changed
    fi
}

# write_file <path> <mode>: stdin to path, only when different. Prints
# "changed" when written.
write_file() {
    local path="$1" mode="$2" tmp
    tmp="$(mktemp)"
    cat > "$tmp"
    if [ -f "$path" ] && cmp -s "$tmp" "$path" \
            && [ "$(stat -c %a "$path")" = "${mode#0}" ]; then
        rm -f "$tmp"
    else
        install -m "$mode" "$tmp" "$path"; rm -f "$tmp"; echo changed
    fi
}

# --- packages ---------------------------------------------------------------

step "packages"
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q "${APT_PACKAGES[@]}"

# --- desktop ----------------------------------------------------------------

step "desktop"
update-alternatives --set x-session-manager /usr/bin/xfce4-session
[ "$(systemctl get-default)" = graphical.target ] || systemctl set-default graphical.target
systemctl enable lightdm
systemctl start lightdm

# --- RDP --------------------------------------------------------------------

step "RDP (xrdp)"
# Own key and certificate per VM, not the shared snakeoil one.
if [ ! -s /etc/xrdp/zn-key.pem ] || [ ! -s /etc/xrdp/zn-cert.pem ]; then
    openssl req -x509 -newkey rsa:3072 -sha256 -days 3650 -nodes \
        -subj "/CN=$(hostname -f)" -addext "subjectAltName=DNS:$(hostname -f)" \
        -keyout /etc/xrdp/zn-key.pem -out /etc/xrdp/zn-cert.pem 2>/dev/null
fi
chown root:xrdp /etc/xrdp/zn-key.pem; chmod 0640 /etc/xrdp/zn-key.pem
chmod 0644 /etc/xrdp/zn-cert.pem
xrdp_changed="$(
    ini_set /etc/xrdp/xrdp.ini Globals security_layer tls
    ini_set /etc/xrdp/xrdp.ini Globals certificate /etc/xrdp/zn-cert.pem
    ini_set /etc/xrdp/xrdp.ini Globals key_file /etc/xrdp/zn-key.pem
    ini_set /etc/xrdp/xrdp.ini Globals ssl_protocols "TLSv1.2, TLSv1.3"
    # clipboard (text and files) on; no sound, no drive redirection
    ini_set /etc/xrdp/xrdp.ini Channels cliprdr true
    ini_set /etc/xrdp/xrdp.ini Channels rdpsnd false
    ini_set /etc/xrdp/xrdp.ini Channels rdpdr false
    ini_set /etc/xrdp/sesman.ini Security AllowRootLogin false
)"
systemctl enable xrdp xrdp-sesman
if [ -n "$xrdp_changed" ]; then
    systemctl restart xrdp-sesman xrdp
else
    systemctl start xrdp-sesman xrdp
fi

# --- fail2ban ---------------------------------------------------------------

step "fail2ban (xrdp jail)"
f2b_changed="$(
write_file /etc/fail2ban/filter.d/zn-xrdp.conf 0644 <<'EOF'
# Failed RDP logins, as logged by xrdp-sesman (devops add-on), e.g.
#   [INFO ] AUTHFAIL: user=bob ip=::ffff:192.0.2.10 time=1795989110
[INCLUDES]
before = common.conf
[Definition]
_daemon = xrdp-ses\w+
failregex = ^%(__prefix_line)s\[INFO \] AUTHFAIL: user=\S* ip=(?:::ffff:)?<ADDR> time=\d+
journalmatch = _SYSTEMD_UNIT=xrdp-sesman.service
EOF
write_file /etc/fail2ban/jail.d/zn-xrdp.conf 0644 <<'EOF'
# RDP: same ban policy as sshd (jail.d/ssh-nft.conf [DEFAULT]: every port,
# 1 h escalating to 7 d). devops add-on.
[xrdp]
enabled = true
port = 3389
filter = zn-xrdp
backend = systemd
EOF
)"
if [ -n "$f2b_changed" ]; then
    systemctl reload-or-restart fail2ban
fi

# --- admin: venv, crawl4ai --------------------------------------------------

step "admin $ADMIN: Python venv with crawl4ai"
as_admin install -d -m 0700 "$ADMIN_HOME/.cache" "$ADMIN_HOME/.cache/tmp"
[ -x "$ADMIN_HOME/.venv/bin/python" ] || as_admin python3 -m venv "$ADMIN_HOME/.venv"
as_admin pip install -q -U pip
as_admin pip install -q -U crawl4ai
# System libraries of its browsers (apt, as root) for both drivers crawl4ai
# uses, then crawl4ai-setup as the admin (browsers into ~/.cache). Its own
# "install --with-deps" step calls sudo: without a terminal (setsid) that
# fails at once instead of asking for a password, and it falls back to the
# browsers alone - the libraries are already there.
for drv in playwright patchright; do
    if [ -x "$ADMIN_HOME/.venv/bin/$drv" ]; then
        PYTHONDONTWRITEBYTECODE=1 "$ADMIN_HOME/.venv/bin/$drv" install-deps chromium
    fi
done
echo "(crawl4ai-setup: its sudo / --with-deps failures below are expected, the libraries were installed above)"
as_admin setsid -w crawl4ai-setup </dev/null

# --- admin: CLI tools -------------------------------------------------------

step "admin $ADMIN: CLI tools"
# Claude CLI, official installer, into ~/.local/bin (updates itself).
if [ ! -x "$ADMIN_HOME/.local/bin/claude" ]; then
    as_admin curl -fsSL -o "$ADMIN_HOME/.cache/tmp/claude-install.sh" https://claude.ai/install.sh
    as_admin bash "$ADMIN_HOME/.cache/tmp/claude-install.sh"
    rm -f "$ADMIN_HOME/.cache/tmp/claude-install.sh"
fi

# --- admin: shell, groups ---------------------------------------------------

step "admin $ADMIN: .bashrc, groups"
BEGIN="# >>> devops add-on >>>"
END="# <<< devops add-on <<<"
bashrc="$ADMIN_HOME/.bashrc"
[ -f "$bashrc" ] || as_admin touch "$bashrc"
new="$(mktemp)"
{
    sed "/^$BEGIN\$/,/^$END\$/d" "$bashrc"
    cat <<EOF
$BEGIN
# venv and ~/.local/bin first; temporary files in ~/.cache/tmp (/tmp is noexec)
export PATH="\$HOME/.venv/bin:\$HOME/.local/bin:\$PATH"
export TMPDIR="\$HOME/.cache/tmp"
$END
EOF
} > "$new"
if cmp -s "$new" "$bashrc"; then
    rm -f "$new"
else
    cat "$new" > "$bashrc"; rm -f "$new"   # keeps owner and mode
    echo ".bashrc: block written"
fi
id -nG "$ADMIN" | tr ' ' '\n' | grep -qx docker || usermod -aG docker "$ADMIN"

# --- checks -----------------------------------------------------------------

step "checks"
fails=0
check() {
    local what="$1"; shift
    if "$@" >/dev/null 2>&1; then echo "ok   $what"; else echo "FAIL $what"; fails=$((fails + 1)); fi
}
check "xrdp active"                  systemctl is-active xrdp
check "xrdp-sesman active"           systemctl is-active xrdp-sesman
check "RDP listening on 3389"        sh -c 'ss -Hltn "sport = :3389" | grep -q .'
check "LightDM enabled"              systemctl is-enabled lightdm
check "default target graphical"     sh -c '[ "$(systemctl get-default)" = graphical.target ]'
check "fail2ban jail xrdp"           fail2ban-client status xrdp
check "venv python"                  as_admin python -c 'import crawl4ai'
check "crawl4ai-doctor"              as_admin crawl4ai-doctor
check "CLI tools (claude)"           as_admin claude --version
check "admin in docker group"        sh -c "id -nG '$ADMIN' | tr ' ' '\n' | grep -qx docker"
check ".bashrc block"                grep -qx "$BEGIN" "$bashrc"
check "AIDE configuration"           aide --config /etc/aide/aide.conf --config-check

# --- AIDE -------------------------------------------------------------------

step "AIDE: accept the changes"
aide-accept

step "versions"
{
    echo "xrdp     $(dpkg-query -W -f '${Version}' xrdp)"
    echo "xfce4    $(dpkg-query -W -f '${Version}' xfce4)"
    echo "crawl4ai $(as_admin pip show crawl4ai 2>/dev/null | sed -n 's/^Version: //p')"
    echo "claude   $(as_admin claude --version 2>/dev/null)"
} | sed 's/^/  /'

if [ "$fails" -gt 0 ]; then
    die "$fails check(s) failed; log: $LOG"
fi
echo
echo "devops: done. RDP to $(hostname -f):3389 as $ADMIN; log: $LOG"
