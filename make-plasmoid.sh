#!/bin/sh
# Build out/pixelbuds-plasma-<version>.plasmoid from package/.
set -e
cd "$(dirname "$0")"
version=$(sed -n 's/.*"Version": "\([^"]*\)".*/\1/p' package/metadata.json)
mkdir -p out
file="out/pixelbuds-plasma-$version.plasmoid"
rm -f "$file"
(cd package && zip -q -r -X "../$file" metadata.json contents)
echo "$file"
