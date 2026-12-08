#!/bin/bash
# Explicit allowlist: fail if fixtures, demo media, test executables, or other files leak in.
set -euo pipefail
app_dir="${1:?Usage: verify-app-bundle.sh '/path/to/AnimeBurnsCleanupTool.app'}"
app_dir="${app_dir%/}"
executable="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app_dir/Contents/Info.plist")"
shader="Contents/Resources/AnimeBurnsCleanupTool_BurnProcessing.bundle"
for required in "Contents/MacOS/$executable" Contents/Resources/THIRD_PARTY_LICENSES.txt Contents/Resources/PrivacyInfo.xcprivacy; do
    test -f "$app_dir/$required" || { printf 'Missing required file: %s\n' "$required" >&2; exit 1; }
done
# Xcode and standalone SwiftPM use different resource-bundle layouts.
if [[ ! -f "$app_dir/$shader/Contents/Resources/Bilateral.metal" && ! -f "$app_dir/$shader/Bilateral.metal" ]]; then
    printf 'Missing Metal processing shader\n' >&2
    exit 1
fi
while IFS= read -r -d '' file; do
    relative="${file#"$app_dir/"}"
    if [[ -L "$file" ]]; then
        printf 'Unexpected symlink in app bundle: %s\n' "$relative" >&2
        exit 1
    fi
    case "$relative" in
        "Contents/MacOS/$executable"|Contents/Info.plist|Contents/PkgInfo|Contents/embedded.provisionprofile|Contents/_CodeSignature/CodeResources) ;;
        Contents/Resources/THIRD_PARTY_LICENSES.txt|Contents/Resources/PrivacyInfo.xcprivacy|Contents/Resources/Assets.car|Contents/Resources/AppIcon.icns) ;;
        "$shader/Info.plist"|"$shader/Bilateral.metal"|"$shader/Contents/Info.plist"|"$shader/Contents/Resources/Bilateral.metal"|"$shader/Contents/_CodeSignature/CodeResources") ;;
        *) printf 'Unexpected file in app bundle: %s\n' "$relative" >&2; exit 1 ;;
    esac
done < <(find "$app_dir" \( -type f -o -type l \) -print0)
printf 'App bundle contents verified: '
du -sh "$app_dir"
