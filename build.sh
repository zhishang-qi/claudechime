#!/usr/bin/env bash
# Build ClaudeNotify.app into build/
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$ROOT/build"
APP="$BUILD/ClaudeNotify.app"
BUNDLE_ID="${BUNDLE_ID:-com.anthropic.claudecode.notify}"

command -v swiftc >/dev/null || {
  echo "error: swiftc not found. Install the Xcode Command Line Tools:" >&2
  echo "  xcode-select --install" >&2
  exit 1
}

rm -rf "$BUILD"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# ---------------------------------------------------------------- icon
# Use the Claude Code logo if the VS Code extension is installed locally.
# The artwork is not redistributed with this repository.
find_logo() {
  local candidates=(
    "$HOME"/.vscode/extensions/anthropic.claude-code-*/resources/claude-logo.png
    "$HOME"/.vscode-insiders/extensions/anthropic.claude-code-*/resources/claude-logo.png
    "$HOME"/.cursor/extensions/anthropic.claude-code-*/resources/claude-logo.png
    "$HOME"/.windsurf/extensions/anthropic.claude-code-*/resources/claude-logo.png
  )
  local f
  for f in "${candidates[@]}"; do
    [ -f "$f" ] && { echo "$f"; return 0; }
  done
  return 1
}

make_icns() {
  local src="$1" out="$2" tmp="$BUILD/AppIcon.iconset"
  rm -rf "$tmp"; mkdir -p "$tmp"
  local s
  for s in 16 32 64 128 256 512; do
    sips -z "$s" "$s" "$src" --out "$tmp/icon_${s}x${s}.png" >/dev/null 2>&1
  done
  cp "$tmp/icon_32x32.png"   "$tmp/icon_16x16@2x.png"
  cp "$tmp/icon_64x64.png"   "$tmp/icon_32x32@2x.png"
  cp "$tmp/icon_256x256.png" "$tmp/icon_128x128@2x.png"
  cp "$tmp/icon_512x512.png" "$tmp/icon_256x256@2x.png"
  iconutil -c icns "$tmp" -o "$out"
}

if LOGO="$(find_logo)"; then
  echo "==> icon: $LOGO"
  make_icns "$LOGO" "$APP/Contents/Resources/AppIcon.icns"
else
  echo "==> icon: Claude Code extension not found, using a placeholder"
  cp "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/GenericApplicationIcon.icns" \
     "$APP/Contents/Resources/AppIcon.icns"
fi

# ---------------------------------------------------------------- plist
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key>               <string>Claude Code</string>
  <key>CFBundleDisplayName</key>        <string>Claude Code</string>
  <key>CFBundleIdentifier</key>         <string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key>         <string>ClaudeNotify</string>
  <key>CFBundleIconFile</key>           <string>AppIcon</string>
  <key>CFBundlePackageType</key>        <string>APPL</string>
  <key>CFBundleShortVersionString</key> <string>1.0.0</string>
  <key>CFBundleVersion</key>            <string>1</string>
  <key>LSMinimumSystemVersion</key>     <string>12.0</string>
  <key>LSUIElement</key>                <true/>
</dict>
</plist>
PLIST

# ---------------------------------------------------------------- binary
echo "==> compiling"
swiftc -O -o "$APP/Contents/MacOS/ClaudeNotify" "$ROOT/Sources/ClaudeNotify/main.swift"

codesign --force --sign - "$APP" >/dev/null 2>&1 || echo "warning: ad-hoc codesign failed" >&2

echo "==> built $APP"
