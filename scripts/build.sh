#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
bin_dir="$(swift build -c release --show-bin-path)"
destination="${APP_DIR:-$PWD/dist/AnimeBurnsCleanupTool.app}"
[[ "$destination" == *.app ]] || { printf 'APP_DIR must end in .app\n' >&2; exit 1; }
mkdir -p "$(dirname "$destination")"
staging="$(mktemp -d "$(dirname "$destination")/.anime-burns-cleanup-tool-build.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
app_dir="$staging/AnimeBurnsCleanupTool.app"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
cp "$bin_dir/AnimeBurnsCleanupTool" "$app_dir/Contents/MacOS/AnimeBurnsCleanupTool"
# SwiftPM resource lookup supports a bundle beside the executable on macOS.
cp -R "$bin_dir/AnimeBurnsCleanupTool_BurnProcessing.bundle" "$app_dir/Contents/Resources/"
cp THIRD_PARTY_LICENSES.txt "$app_dir/Contents/Resources/"
cp Xcode/PrivacyInfo.xcprivacy "$app_dir/Contents/Resources/"
cp Xcode/AppIcon.icns "$app_dir/Contents/Resources/"
cat > "$app_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AnimeBurnsCleanupTool</string>
<key>CFBundleIdentifier</key><string>com.makevoid.anime-burns-cleanup-tool</string>
<key>CFBundleName</key><string>AnimeBurnsCleanupTool</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>CFBundleDocumentTypes</key><array>
<dict><key>CFBundleTypeName</key><string>Image</string><key>CFBundleTypeRole</key><string>Viewer</string><key>LSHandlerRank</key><string>Alternate</string><key>LSItemContentTypes</key><array><string>public.image</string></array></dict>
<dict><key>CFBundleTypeName</key><string>Movie</string><key>CFBundleTypeRole</key><string>Viewer</string><key>LSHandlerRank</key><string>Alternate</string><key>LSItemContentTypes</key><array><string>public.movie</string></array></dict>
</array>
</dict></plist>
PLIST
codesign --force --deep --sign - "$app_dir"
./scripts/verify-app-bundle.sh "$app_dir"
# Replace only after packaging succeeds; rebuilding cannot retain stale test assets.
rm -rf "$destination"
mv "$app_dir" "$destination"
printf 'Built %s\n' "$destination"
