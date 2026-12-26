#!/usr/bin/env bash
# Build dist/Gloaming-<version>.zip with Gloaming/ at the zip root,
# ready to extract straight into Interface/AddOns.
set -euo pipefail
cd "$(dirname "$0")"
version=$(sed -n 's/^## Version: *//p' Gloaming/Gloaming.toc | tr -d '\r')
out="dist/Gloaming-${version}.zip"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p dist
cp -r Gloaming "$stage/"
cp LICENSE "$stage/Gloaming/"
rm -f "$out"
(cd "$stage" && zip -qr - Gloaming) > "$out"
echo "$out"
