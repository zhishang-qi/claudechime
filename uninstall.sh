#!/usr/bin/env bash
# 卸载
set -euo pipefail

APP="$HOME/Applications/ClaudeNotify.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

pkill -f "ClaudeNotify.app/Contents/MacOS/ClaudeNotify" 2>/dev/null || true

if [ -d "$APP" ]; then
  "$LSREGISTER" -u "$APP" 2>/dev/null || true
  rm -rf "$APP"
  echo "removed $APP"
fi

for BIN_DIR in "${PREFIX:-$HOME/.local/bin}" /usr/local/bin; do
  if [ -f "$BIN_DIR/notify" ] && grep -q ClaudeNotify "$BIN_DIR/notify" 2>/dev/null; then
    rm -f "$BIN_DIR/notify"
    echo "removed $BIN_DIR/notify"
  fi
done

echo "done. You may also want to remove the entry in System Settings > Notifications."
