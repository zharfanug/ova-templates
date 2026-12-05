#!/usr/bin/env bash
# CI release job: repackage the build kept by build-all.sh with the
# release version - no new build, so the released disks are the ones that
# were built (and tested) from this commit.
#   $OVA_KEEP_DIR/build/  -> build/<ID>/*.ova (+ .ova.sha256, .ovf) and
#                            *.qcow2 (+ .qcow2.sha256), .manifest.json with
#                            the release version, here
# Needs PRODUCT_VERSION (from the tag). Fails when the kept build is not
# from the commit being released, or was built for another version (its
# target version, baked into the images, must be the tag's). Writes the
# IDs to $GITHUB_OUTPUT.
set -euo pipefail

# platform_format (ova / qcow2 per platform)
# shellcheck source=../../scripts/lib/common.sh
. scripts/lib/common.sh
die() { echo "::error::$*" >&2; exit 1; }

keep="${OVA_KEEP_DIR:-$HOME/ova-builds}"
slot="$keep/build"
: "${PRODUCT_VERSION:?PRODUCT_VERSION is not set}"

[ -s "$slot/COMMIT" ] && [ -s "$slot/BUILDS" ] \
  || die "no successful build kept on this runner: push main and let the build workflow finish first"
have="$(cat "$slot/COMMIT")"
# BUILD_COMMIT: for runs outside a checkout (local tests).
want="${BUILD_COMMIT:-$(git rev-parse HEAD)}"
[ "$have" = "$want" ] \
  || die "the kept build is from ${have:0:12}, the tag is on ${want:0:12}: push main, let the build workflow finish (and test it), then tag"

# The images say which version they are (/etc/<prefix>-release): only
# that version can be released from them.
while read -r id template platform; do
  [ -n "$id" ] || continue
  c="$slot/$id/$template-$platform.contents.json"
  target="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1])).get("target_version", ""))' "$c" 2>/dev/null || true)"
  [ "$target" = "$PRODUCT_VERSION" ] \
    || die "$template ($platform, build $id) was built for version '${target:-none}', not $PRODUCT_VERSION: tag v${target:-X.Y.Z}, or rebuild with TARGET_VERSION=$PRODUCT_VERSION"
done < "$slot/BUILDS"

ids=()
# The build list is read on fd 3: the builder (docker run -i) would
# otherwise consume the rest of it from stdin.
while read -r id template platform <&3; do
  [ -n "$id" ] || continue
  echo "== $id: $template ($platform) -> version $PRODUCT_VERSION"
  mkdir -p build/"$id" logs/"$id"
  cp --sparse=always "$slot/$id/$template-$platform.img" \
    "$slot/$id/$template-$platform-swap.img" \
    "$slot/$id/$template-$platform.contents.json" build/"$id"/
  # make-ova / make-qcow2 run as root in the builder; hand the output back.
  format="$(platform_format "$platform")"
  # shellcheck disable=SC2016  # expanded inside the container
  ID="$id" docker/run.sh sh -c \
    'python3 "scripts/make-$4.py" "$1" "$2" "build/$3"; rc=$?; chown -R "$HOST_UID:$HOST_GID" "build/$3"; exit $rc' \
    sh "$template" "$platform" "$id" "$format" < /dev/null 2>&1 | tee "logs/$id/$format-release-$platform.log"
  [ "${PIPESTATUS[0]}" -eq 0 ] || die "packaging $template ($platform) failed"
  rm -f build/"$id"/*.img
  case " ${ids[*]} " in *" $id "*) ;; *) ids+=("$id") ;; esac
done 3< "$slot/BUILDS"
[ "${#ids[@]}" -eq "$(awk 'NF' "$slot/BUILDS" | awk '{print $1}' | sort -u | wc -l)" ] \
  || die "packaged ${#ids[@]} build(s), the kept build lists more"

echo "ids=${ids[*]}" >> "${GITHUB_OUTPUT:-/dev/null}"
