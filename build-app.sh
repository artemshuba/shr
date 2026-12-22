#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
swift build
bin="$(swift build --show-bin-path)"
app="Silent Hill Viewer.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
ditto "$bin/SilentHillViewer" "$app/Contents/MacOS/SilentHillViewer"
ditto "$bin/Atomic_AtomicBase.bundle" "$app/Contents/Resources/Atomic_AtomicBase.bundle"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>SilentHillViewer</string>
<key>CFBundleIdentifier</key><string>local.atomic.silenthillviewer</string>
<key>CFBundleName</key><string>Silent Hill Viewer</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSMinimumSystemVersion</key><string>27.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app"
