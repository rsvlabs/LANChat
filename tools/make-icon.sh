#!/bin/sh
# Regenerates Resources/AppIcon.icns. Only needed after changing make-icon.swift.
set -e
cd "$(dirname "$0")/.."
mkdir -p build Resources
rm -rf build/AppIcon.iconset
swiftc tools/make-icon.swift -o build/make-icon
./build/make-icon build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
echo "Wrote Resources/AppIcon.icns"
