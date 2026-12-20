#!/usr/bin/env bash
# Build the release tarball: the repo contents at HEAD plus the pinned
# morse_driver source, so install.sh works on a board without GitHub access.
#   ./scripts/make-release.sh            -> dist/a733-halow-v<VERSION>.tar.gz
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

MORSE_TAG="mm6108-2.3.0"
ver="$(cat VERSION)"
name="a733-halow-v$ver"
out="dist/$name"

rm -rf "$out" "dist/$name.tar.gz" "dist/$name.tar.gz.sha256"
mkdir -p "$out/src"
git archive --format=tar HEAD | tar -C "$out" -xf -
git -c advice.detachedHead=false clone -q --depth 1 --branch "$MORSE_TAG" --recurse-submodules --shallow-submodules \
	https://github.com/MorseMicro/morse_driver.git "$out/src/morse_driver"
rm -rf "$out/src/morse_driver/.git" "$out/src/morse_driver/mmrc-submodule/.git"
echo "$MORSE_TAG" > "$out/src/morse_driver/MORSE_TAG"

# Patches must apply to the bundled source.
tmp="$(mktemp -d)"
cp -a "$out/src/morse_driver" "$tmp/"
for p in patches/*.patch; do patch -d "$tmp/morse_driver" -p1 --forward --quiet < "$p"; done
rm -rf "$tmp"

(cd "$out" && sha256sum -c --quiet SHA256SUMS)
tar -C dist --owner=0 --group=0 -czf "dist/$name.tar.gz" "$name"
(cd dist && sha256sum "$name.tar.gz" > "$name.tar.gz.sha256")
cat "dist/$name.tar.gz.sha256"
