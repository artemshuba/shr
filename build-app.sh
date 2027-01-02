#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

# Builds SHR.app for this Mac. With --release it builds the app of a release, as GitHub Actions does.
configuration=debug
case "${1:-}" in
  "") ;;
  --release) configuration=release ;;
  *) echo "usage: ./build-app.sh [--release]" >&2; exit 64 ;;
esac

swift build -c "$configuration"
bin="$(swift build -c "$configuration" --show-bin-path)"
app="SHR.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
ditto "$bin/SHR" "$app/Contents/MacOS/SHR"
# The shaders and tables of each package.
for bundle in "$bin"/*.bundle; do
  ditto "$bundle" "$app/Contents/Resources/${bundle:t}"
done
# The licenses of the game and of the engine inside it.
atomic="${ATOMIC_PATH:-.build/checkouts/Atomic}"
ditto LICENSE "$app/Contents/Resources/LICENSE"
ditto "$atomic/LICENSE" "$app/Contents/Resources/Atomic-LICENSE"
ditto "$atomic/THIRD_PARTY_NOTICES.md" "$app/Contents/Resources/Atomic-THIRD_PARTY_NOTICES.md"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>SHR</string>
<key>CFBundleIdentifier</key><string>com.atomic.shr</string>
<key>CFBundleName</key><string>SHR</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSApplicationCategoryType</key><string>public.app-category.games</string>
<key>LSMinimumSystemVersion</key><string>27.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app"
