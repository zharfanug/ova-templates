#!/bin/bash
# vscode-remote add-on: lets VS Code Remote-SSH (and similar editors that
# tunnel to a server they start on the VM) connect to this VM. Any
# template. Docs: docs/extras/vscode-remote.md
#
# Usage, as the admin (the version is the tag in the URL):
#   curl -fsSLO https://raw.githubusercontent.com/zharfanug/ova-templates/vX.Y.Z/extras/vscode-remote/debian/install.sh
#   sudo bash install.sh
#
# The templates turn all SSH forwarding off (CIS, DisableForwarding yes).
# Remote-SSH needs local TCP forwarding to the server it starts on the VM,
# so this allows exactly that: "ssh -L" / "-D" to this VM itself
# (127.0.0.1 / localhost) only. Agent, X11 and socket forwarding stay off,
# remote forwarding ("ssh -R") too, and the VM cannot be used as a jump
# host to other machines. Safe to run again.
set -euo pipefail

CONF=/etc/ssh/sshd_config.d/05-vscode-remote.conf
LOG=/var/log/zn-vscode-remote-install.log

die() { echo "vscode-remote: $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "needs root: sudo bash $0"
[ -f /etc/zn-release ] || die "not a VM from these templates (no /etc/zn-release)"
[ -f /etc/ssh/sshd_config.d/20-cis.conf ] || die "no /etc/ssh/sshd_config.d/20-cis.conf: unexpected SSH configuration"

[ -f "$LOG" ] || install -m 0600 /dev/null "$LOG"
exec > >(tee -a "$LOG") 2>&1
echo "== vscode-remote install $(date -Is) on $(hostname -f)"

# sshd uses the first value it reads for a setting, and reads the drop-ins
# in name order: 05- comes before 20-cis.conf (DisableForwarding yes).
tmp="$(mktemp)"
cat > "$tmp" <<'EOF'
# vscode-remote add-on: VS Code Remote-SSH tunnels to the server it starts
# on this VM. Local TCP forwarding to this VM only; read before
# 20-cis.conf, so these values win (sshd: first value wins).
DisableForwarding no
AllowTcpForwarding local
PermitOpen 127.0.0.1:* localhost:*
AllowAgentForwarding no
AllowStreamLocalForwarding no
X11Forwarding no
PermitTunnel no
EOF
if [ -f "$CONF" ] && cmp -s "$tmp" "$CONF" && [ "$(stat -c %a "$CONF")" = 600 ]; then
    rm -f "$tmp"
    echo "$CONF: already in place"
else
    install -m 0600 "$tmp" "$CONF"; rm -f "$tmp"
    sshd -t || { rm -f "$CONF"; die "sshd rejected the configuration; removed $CONF"; }
    systemctl reload ssh
    echo "$CONF: written, ssh reloaded"
fi

echo "== checks"
fails=0
eff="$(sshd -T)"
expect() {
    if grep -qFix "$1" <<<"$eff"; then echo "ok   sshd: $1"
    else echo "FAIL sshd: $1 (got: $(grep -i "^${1%% *} " <<<"$eff"))"; fails=$((fails + 1)); fi
}
expect "disableforwarding no"
expect "allowtcpforwarding local"
expect "permitopen 127.0.0.1:* localhost:*"
expect "allowagentforwarding no"
expect "allowstreamlocalforwarding no"
expect "x11forwarding no"
expect "permittunnel no"
if [ "$(stat -c %a "$CONF")" = 600 ]; then echo "ok   $CONF mode 0600"; else echo "FAIL $CONF mode 0600"; fails=$((fails + 1)); fi
if systemctl is-active -q ssh; then echo "ok   ssh active"; else echo "FAIL ssh active"; fails=$((fails + 1)); fi

echo "== AIDE: accept the change"
aide-accept

[ "$fails" -eq 0 ] || die "$fails check(s) failed; log: $LOG"
echo
echo "vscode-remote: done. Connect with VS Code Remote-SSH to $(hostname -f), port 10022; log: $LOG"
