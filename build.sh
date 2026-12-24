#!/bin/sh
# ./build.sh          build Timespent.app for Apple silicon and Intel, and pack build/Timespent.zip
# ./build.sh install  also copy it to /Applications and open it
set -eu
cd "$(dirname "$0")"
version=1.0.1

app=build/Timespent.app
rm -rf build
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
for arch in arm64 x86_64; do
    swift build -c release --triple "$arch-apple-macosx14.0" --product Timespent
done
lipo -create -output "$app/Contents/MacOS/Timespent" \
    .build/arm64-apple-macosx/release/Timespent .build/x86_64-apple-macosx/release/Timespent
cp Timespent.icns "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.nabwinsaud.timespent</string>
<key>CFBundleName</key><string>Timespent</string>
<key>CFBundleExecutable</key><string>Timespent</string>
<key>CFBundleIconFile</key><string>Timespent</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app"
ditto -c -k --keepParent "$app" build/Timespent.zip
echo "Timespent $version  sha256 $(shasum -a 256 build/Timespent.zip | cut -d' ' -f1)"

if [ "${1:-}" = install ]; then
    pkill -x Timespent || true
    while pgrep -xq Timespent; do sleep 0.2; done
    rm -rf /Applications/Timespent.app
    cp -R "$app" /Applications/
    open /Applications/Timespent.app
fi
