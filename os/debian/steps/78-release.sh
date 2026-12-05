#!/usr/bin/env bash
# Release file baked into the image (both platforms): /etc/<prefix>-release
# with <PREFIX>_TEMPLATE, <PREFIX>_VERSION (the build's target version,
# TARGET_VERSION; left out when there is none) and <PREFIX>_BUILD (build
# ID). prefix = OVA_PREFIX, "template" when that is empty. Nothing changes
# it later: a release publishes these disks only under that version.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

[ -n "${ID:-}" ] || die "ID (build ID) is not set"
prefix="${OVA_PREFIX:-template}"
var="$(printf '%s' "$prefix" | tr '[:lower:]' '[:upper:]' | tr -c 'A-Z0-9' '_')"
{
  printf '%s_TEMPLATE="%s"\n' "$var" "$TEMPLATE"
  [ -z "${TARGET_VERSION:-}" ] || printf '%s_VERSION="%s"\n' "$var" "$TARGET_VERSION"
  printf '%s_BUILD="%s"\n' "$var" "$ID"
} > "$TARGET/etc/$prefix-release"
chmod 644 "$TARGET/etc/$prefix-release"
cat "$TARGET/etc/$prefix-release"
