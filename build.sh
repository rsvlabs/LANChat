#!/bin/sh
# Builds build/LANChat.app (Apple Silicon and Intel) and a zip to copy to the other Mac.
set -e
cd "$(dirname "$0")"
app=build/LANChat.app
rm -rf "$app" build/LANChat.zip
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/AppIcon.icns "$app/Contents/Resources/"

for arch in arm64 x86_64; do
    swiftc -O -swift-version 5 -parse-as-library -target "$arch-apple-macos14.0" \
        Sources/*.swift -o "build/LANChat-$arch"
done
lipo -create build/LANChat-arm64 build/LANChat-x86_64 -output "$app/Contents/MacOS/LANChat"
rm build/LANChat-arm64 build/LANChat-x86_64

cp Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"
ditto -c -k --keepParent "$app" build/LANChat.zip
echo "Built $app and build/LANChat.zip"
