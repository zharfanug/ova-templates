#!/usr/bin/env bash
# Login banners and MOTD: /etc/issue and /etc/issue.net come from the
# rootfs overlay; the static MOTD is empty; the zn-motd summary shows at
# interactive logins. zn-motd is downloaded at build time (latest GitHub
# release, checked against its published SHA-256); the build fails if it
# can't be fetched or verified.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

ZN_MOTD_BASE="https://github.com/zharfanug/zn-motd/releases/latest/download"
ZN_MOTD_ASSET=zn-motd.bash   # the bash build, as zn-motd's installer picks with bash
PREFIX=/opt/zn-motd

: > "$TARGET/etc/motd"
chmod 0644 "$TARGET/etc/motd"
mkdir -p "$TARGET/etc/update-motd.d"
find "$TARGET/etc/update-motd.d" -mindepth 1 -delete

log "downloading $ZN_MOTD_BASE/$ZN_MOTD_ASSET"
for f in "$ZN_MOTD_ASSET" "$ZN_MOTD_ASSET.sha256"; do
  curl -fsSL --retry 3 --connect-timeout 10 --max-time 60 \
    -o "$STATE/$f" "$ZN_MOTD_BASE/$f" || die "zn-motd: download of $f failed"
done
expected=$(awk '{print $1; exit}' "$STATE/$ZN_MOTD_ASSET.sha256")
actual=$(sha256sum "$STATE/$ZN_MOTD_ASSET" | awk '{print $1}')
[ -n "$expected" ] && [ "$expected" = "$actual" ] \
  || die "zn-motd: checksum mismatch (expected '$expected', got '$actual')"
bash -n "$STATE/$ZN_MOTD_ASSET" || die "zn-motd: syntax error"
version=$(sed -n 's/^TOOL_VERSION=\([0-9][0-9.]*\)$/\1/p' "$STATE/$ZN_MOTD_ASSET" | head -n 1)
[ -n "$version" ] || die "zn-motd: no TOOL_VERSION in the downloaded file"
log "zn-motd $version (sha256 $actual)"

# The layout of zn-motd's own installer as root (zn-motd -U later replaces
# it in place): the program in $PREFIX/bin, linked from /usr/local/bin.
install -d -o root -g root -m 0755 "$TARGET$PREFIX" "$TARGET$PREFIX/bin"
install -o root -g root -m 0755 "$STATE/$ZN_MOTD_ASSET" "$TARGET$PREFIX/bin/zn-motd"
ln -sfn "$PREFIX/bin/zn-motd" "$TARGET/usr/local/bin/zn-motd"

# zn-motd's own setup (no network): settings file $PREFIX/conf/zn-motd.conf
# and the login hook /etc/profile.d/zn-motd.sh, exactly as it writes them.
in_chroot "$PREFIX/bin/zn-motd" --post-install || die "zn-motd: --post-install failed"
[ -f "$TARGET$PREFIX/conf/zn-motd.conf" ] || die "zn-motd: no settings file after --post-install"
[ -f "$TARGET/etc/profile.d/zn-motd.sh" ] || die "zn-motd: no login hook after --post-install"
