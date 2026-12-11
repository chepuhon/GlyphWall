#!/bin/bash
# Build a universal release bundle on a Mac with Xcode.
set -euo pipefail

project="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
destination="${1:-"$project/dist"}"
mkdir -p "$destination"
destination="$(cd "$destination" && pwd)"
scratch="${GLYPHWALL_BUILD_DIR:-"$destination/.swift-build"}"
application="$destination/GlyphWall.app"
archive="$destination/GlyphWall-1.0.0-macOS-universal.zip"

if [[ -e "$application" || -L "$application" || -e "$archive" || -L "$archive" ]]; then
  echo "Choose a fresh output directory: GlyphWall.app or the ZIP already exists." >&2
  exit 1
fi

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
build=(swift build --package-path "$project" --scratch-path "$scratch" --configuration release --arch arm64 --arch x86_64)
xcrun "${build[@]}"
products="$(xcrun "${build[@]}" --show-bin-path)"
test -x "$products/GlyphWall"
test -d "$products/GlyphWall_GlyphWall.bundle"

mkdir -p "$application/Contents/MacOS" "$application/Contents/Resources"
cp "$products/GlyphWall" "$application/Contents/MacOS/"
ditto "$products/GlyphWall_GlyphWall.bundle" "$application/Contents/Resources/GlyphWall_GlyphWall.bundle"
cp "$project/LICENSE" "$application/Contents/Resources/LICENSE.txt"
cp "$project/docs/SCENES-LICENSE.txt" "$application/Contents/Resources/SCENES-LICENSE.txt"

cat > "$application/Contents/Info.plist" <<'GLYPHWALL_INFO'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>GlyphWall</string>
<key>CFBundleIdentifier</key><string>io.github.chepuhon.GlyphWall</string>
<key>CFBundleName</key><string>GlyphWall</string>
<key>CFBundleDisplayName</key><string>GlyphWall</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
GLYPHWALL_INFO

plutil -lint "$application/Contents/Info.plist"
archs="$(lipo -archs "$application/Contents/MacOS/GlyphWall")"
[[ " $archs " = *' arm64 '* && " $archs " = *' x86_64 '* ]]
codesign --force --sign - "$application"
codesign --verify --deep --strict "$application"
"$application/Contents/MacOS/GlyphWall" --validate-resources --require-scenes
ditto -c -k --sequesterRsrc --keepParent "$application" "$archive"
unzip -tq "$archive"
shasum -a 256 "$archive"
printf 'Created %s\n' "$archive"
