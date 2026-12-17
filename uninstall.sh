#!/usr/bin/env bash
# 卸载: 删除 app、命令、hook 脚本，并把 Stop hook 从 settings.json 里摘掉
set -euo pipefail

APP="$HOME/Applications/ClaudeChime.app"
BIN_DIR="${PREFIX:-$HOME/.local/bin}"
HOOK_SCRIPT="$HOME/.claude/notify-hook.sh"
SETTINGS="$HOME/.claude/settings.json"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

pkill -f "ClaudeChime.app/Contents/MacOS/ClaudeChime" 2>/dev/null || true
pkill -f "ClaudeNotify.app/Contents/MacOS/ClaudeNotify" 2>/dev/null || true

LEGACY_APP="$HOME/Applications/ClaudeNotify.app"
if [ -d "$LEGACY_APP" ]; then
  "$LSREGISTER" -u "$LEGACY_APP" 2>/dev/null || true
  rm -rf "$LEGACY_APP"
  echo "removed legacy $LEGACY_APP"
fi

if [ -d "$APP" ]; then
  "$LSREGISTER" -u "$APP" 2>/dev/null || true
  rm -rf "$APP"
  echo "removed $APP"
fi

for d in "$BIN_DIR" /usr/local/bin; do
  if [ -f "$d/notify" ] && grep -q ClaudeChime "$d/notify" 2>/dev/null; then
    rm -f "$d/notify"
    echo "removed $d/notify"
  fi
done

if [ -f "$SETTINGS" ] && command -v jq >/dev/null 2>&1 && jq -e . "$SETTINGS" >/dev/null 2>&1; then
  if jq -e --arg c "$HOOK_SCRIPT" \
       '[.hooks.Stop[]?.hooks[]? | select(.command == $c)] | length > 0' "$SETTINGS" >/dev/null; then
    cp "$SETTINGS" "$SETTINGS.bak.$(date +%Y%m%d-%H%M%S)"
    tmp="$(mktemp)"
    jq --arg c "$HOOK_SCRIPT" '
      .hooks.Stop |= map(.hooks |= map(select(.command != $c)))
      | .hooks.Stop |= map(select(.hooks | length > 0))
      | (if (.hooks.Stop | length) == 0 then del(.hooks.Stop) else . end)
      | (if (.hooks | length) == 0 then del(.hooks) else . end)
    ' "$SETTINGS" > "$tmp"
    mv "$tmp" "$SETTINGS"
    echo "removed Stop hook from $SETTINGS (backup kept alongside)"
  fi
fi

[ -f "$HOOK_SCRIPT" ] && { rm -f "$HOOK_SCRIPT"; echo "removed $HOOK_SCRIPT"; }

echo "done. You may also want to remove the entry in System Settings > Notifications."
