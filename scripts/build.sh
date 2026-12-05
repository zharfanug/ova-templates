#!/usr/bin/env bash
# Build one template: an OVA (vmware) or qcow2 disks (qemu) per platform.
#
# Usage: scripts/build.sh <template> [platform...]
#   <template>  name of a file in templates/ without .env,
#               e.g. debian-13-amd64-efi
#   platform    vmware, qemu (default: every platform in the template's
#               PLATFORMS)
#
# Each run gets an ID (YYYYMMDDhhmm, start time):
#   build/<ID>/  images, OVAs and qcow2 disks
#   logs/<ID>/   all logs (never deleted by this script)
#
# At the start, old build folders are pruned: the 3 newest builds and the
# 2 newest finished ones (with an OVA or qcow2 disk) are kept.
#
# Environment:
#   ID=<YYYYMMDDhhmm>  reuse an existing build/<ID>/ and logs/<ID>/
#                      instead of starting a new run
#   TARGET_VERSION=X.Y.Z  the release this build is for, baked into the
#                      image (/etc/<prefix>-release, manifest); default:
#                      the latest vX.Y.Z tag + 1 patch (none without tags).
#                      A release must use this version (docs/releases.md).

# shellcheck source-path=SCRIPTDIR
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/common.sh
. "$REPO_ROOT/scripts/lib/common.sh"
# shellcheck source=lib/ids.sh
. "$REPO_ROOT/scripts/lib/ids.sh"

usage() {
  sed -n '2,/^$/{s/^# \{0,1\}//;p}' "$0" >&2
  exit 2
}

[ $# -ge 1 ] || usage
case "$1" in -h|--help) usage ;; esac

template="$1"
shift

load_env
load_template "$template"

if [ $# -gt 0 ]; then
  platforms=("$@")
else
  # shellcheck disable=SC2153  # PLATFORMS comes from the template
  read -r -a platforms <<< "$PLATFORMS"
fi
for p in "${platforms[@]}"; do
  template_supports "$p" || die "$template does not support platform '$p' (PLATFORMS=\"$PLATFORMS\")"
done

cd "$REPO_ROOT"

if [ -n "${ID:-}" ]; then
  valid_id "$ID" || die "ID must look like YYYYMMDDhhmm, got '$ID'"
  [ -d "build/$ID" ] || die "no build/$ID/ to reuse"
else
  ID="$(new_id)"
  [ ! -e "build/$ID" ] || die "build/$ID/ already exists (one build per minute; set ID=$ID to reuse it)"
fi
# The ID is also {timestamp} in PRODUCT_VERSION (same for every platform).
export ID

# Target version: given, or the next patch after the latest release tag
# reachable from this commit.
if [ -n "${TARGET_VERSION:-}" ]; then
  [[ "$TARGET_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
    || die "TARGET_VERSION must be X.Y.Z, got '$TARGET_VERSION'"
else
  latest="$(git -C "$REPO_ROOT" tag --list 'v[0-9]*.[0-9]*.[0-9]*' --merged HEAD 2>/dev/null \
            | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sed 's/^v//' | sort -V | tail -n1 || true)"
  if [ -n "$latest" ]; then
    IFS=. read -r maj min pat <<< "$latest"
    TARGET_VERSION="$maj.$min.$((pat + 1))"
  else
    TARGET_VERSION=""
  fi
fi
export TARGET_VERSION

LOGDIR="logs/$ID"
OUTDIR="build/$ID"
mkdir -p "$LOGDIR" "$OUTDIR"

exec > >(tee -a "$LOGDIR/build.log") 2>&1

log "template:  $template"
log "platforms: ${platforms[*]}"
log "ID:        $ID"
log "target:    ${TARGET_VERSION:-none (no release tag found; set TARGET_VERSION)}"
log "output:    $OUTDIR/"
log "logs:      $LOGDIR/"

# The builder runs as root, so files in build/ are root-owned: deleting
# and cleaning up is done inside the container too.
in_builder() { BUILDER_NO_BUILD=1 "$REPO_ROOT/docker/run.sh" "$@" </dev/null; }

# docs/watched-paths.md is generated from the AIDE / auditd rule files.
python3 scripts/watched-paths.py --check \
  || die "docs/watched-paths.md is out of date: run scripts/watched-paths.py"

log "builder image"
docker build --network "${BUILDER_NETWORK:-host}" \
  -t "${BUILDER_IMAGE:-ova-templates-builder:latest}" \
  -f docker/Dockerfile docker > "$LOGDIR/docker-build.log" 2>&1 \
  || die "builder image failed (see $LOGDIR/docker-build.log)"

prune=$(builds_to_prune "$ID")
if [ -n "$prune" ]; then
  for d in $prune; do
    log "pruning build/$d/"
    echo "$(date '+%F %T') pruned build/$d/" >> "$LOGDIR/prune.log"
  done
  # shellcheck disable=SC2086
  in_builder sh -c 'cd build && rm -rf -- "$@"' sh $prune
fi

# A failed image build can leave its image attached (loop device plus
# kpartx partition mappings). Detach only the loop devices backed by this
# run's images, matched by inode.
cleanup_loops() {
  local img inodes=""
  for img in "$OUTDIR"/*.img; do
    [ -f "$img" ] && inodes="$inodes $(stat -c %i "$img")"
  done
  [ -n "$inodes" ] || return 0
  # shellcheck disable=SC2016,SC2086
  in_builder sh -c '
    for ino in "$@"; do
      for loop in $(losetup -a | awk -F: -v ino=":$ino" "index(\$0, ino \" (\") {print \$1}"); do
        echo "detaching $loop (image inode $ino)"
        kpartx -d "$loop" || true
        for m in $(dmsetup ls 2>/dev/null | awk -v n="${loop#/dev/}p" "index(\$1, n) == 1 {print \$1}"); do
          dmsetup remove "$m" && echo "removed mapping $m"
        done
        losetup -d "$loop" && echo "detached $loop"
      done
    done
  ' sh $inodes >> "$LOGDIR/cleanup.log" 2>&1 || true
}

# Output is written as root inside the builder; hand it to the caller.
give_back() {
  # shellcheck disable=SC2016  # expanded inside the container
  in_builder sh -c 'chown -R "$HOST_UID:$HOST_GID" "$1"' sh "$OUTDIR" || true
}

fail() {
  log "FAILED: $1 (see $2)"
  cleanup_loops
  give_back
  [ -s "$LOGDIR/cleanup.log" ] && log "loop devices of this run cleaned up (see $LOGDIR/cleanup.log)"
  exit 1
}

for p in "${platforms[@]}"; do
  img="$(image_file "$p")"
  format="$(platform_format "$p")"

  log "[$p] image -> $OUTDIR/$img"
  in_builder scripts/build-image.sh "$template" "$p" "$OUTDIR" \
    > "$LOGDIR/image-$p.log" 2>&1 \
    || fail "[$p] image" "$LOGDIR/image-$p.log"

  log "[$p] $format -> $OUTDIR/$(output_files "$p" | head -n1)"
  in_builder python3 "scripts/make-$format.py" "$template" "$p" "$OUTDIR" \
    > "$LOGDIR/$format-$p.log" 2>&1 \
    || fail "[$p] $format" "$LOGDIR/$format-$p.log"
done

give_back

log "done"
for p in "${platforms[@]}"; do
  while read -r f; do log "  $OUTDIR/$f"; done < <(output_files "$p")
done
