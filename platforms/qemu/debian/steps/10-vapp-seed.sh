#!/usr/bin/env bash
# vapp-seed: settings from the VM's cloud-init drive, defaults from the
# build settings, enable the units (release file: 78-release.sh).
set -euo pipefail
# shellcheck source=../../../../os/debian/steps/lib.sh
. "$REPO_ROOT/os/debian/steps/lib.sh"

mkdir -p "$TARGET/etc/vapp-seed"
echo cidata > "$TARGET/etc/vapp-seed/source"
chmod 644 "$TARGET/etc/vapp-seed/source"
python3 - "$DEFAULT_DOMAIN" "$DEFAULT_USERNAME" "$DEFAULT_TIMEZONE" \
  > "$TARGET/etc/vapp-seed/defaults.json" <<'PY'
import json, sys
domain, user, tz = sys.argv[1:]
print(json.dumps({"vm_domain": domain, "vm_username": user, "vm_timezone": tz}, indent=2))
PY
chmod 644 "$TARGET/etc/vapp-seed/defaults.json"
cat "$TARGET/etc/vapp-seed/defaults.json"

in_chroot systemctl enable vapp-seed.service vapp-seed-recheck.timer aide-vapp-accept.timer
