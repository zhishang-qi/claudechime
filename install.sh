#!/usr/bin/env bash
# 安装: 编译 app、装命令、并把 Stop hook 写进 Claude Code 的 settings.json
#
#   ./install.sh              全部安装（含自动通知 hook）
#   ./install.sh --no-hook    只装 app 和命令，不动 settings.json
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="$HOME/Applications"
APP="$DEST/ClaudeChime.app"
BIN_DIR="${PREFIX:-$HOME/.local/bin}"
NOTIFY_BIN="$BIN_DIR/notify"
CLAUDE_DIR="$HOME/.claude"
HOOK_SCRIPT="$CLAUDE_DIR/notify-hook.sh"
SETTINGS="$CLAUDE_DIR/settings.json"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

WANT_HOOK=1
for arg in "$@"; do
  case "$arg" in
    --no-hook) WANT_HOOK=0 ;;
    -h|--help)
      sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

# ---------------------------------------------------------------- app
"$ROOT/build.sh"

echo "==> installing app to $APP"
mkdir -p "$DEST"
rm -rf "$APP"
cp -R "$ROOT/build/ClaudeChime.app" "$APP"
# 向 LaunchServices 注册，通知才会以 ClaudeChime.app 的身份出现
"$LSREGISTER" -f "$APP" 2>/dev/null || true

# 清理旧名字（claude-notify 时期）装过的 app
LEGACY_APP="$DEST/ClaudeNotify.app"
if [ -d "$LEGACY_APP" ]; then
  "$LSREGISTER" -u "$LEGACY_APP" 2>/dev/null || true
  rm -rf "$LEGACY_APP"
  echo "==> removed legacy app $LEGACY_APP"
fi

# ---------------------------------------------------------------- command
echo "==> installing command to $NOTIFY_BIN"
mkdir -p "$BIN_DIR"
install -m 755 "$ROOT/bin/notify" "$NOTIFY_BIN"

# ---------------------------------------------------------------- hook
if [ "$WANT_HOOK" = "1" ]; then
  echo "==> installing Stop hook"
  mkdir -p "$CLAUDE_DIR"
  sed "s|__NOTIFY_BIN__|$NOTIFY_BIN|" "$ROOT/hooks/notify-hook.sh" > "$HOOK_SCRIPT"
  chmod +x "$HOOK_SCRIPT"

  if ! command -v jq >/dev/null 2>&1; then
    echo "    jq not found — skipping settings.json update."
    echo "    Add this Stop hook manually in /hooks:"
    echo "        $HOOK_SCRIPT"
  else
    [ -f "$SETTINGS" ] || printf '{}\n' > "$SETTINGS"

    if ! jq -e . "$SETTINGS" >/dev/null 2>&1; then
      echo "    warning: $SETTINGS is not valid JSON — hook not added." >&2
      echo "    file left untouched; fix it, then rerun ./install.sh" >&2
    else
      cp "$SETTINGS" "$SETTINGS.bak.$(date +%Y%m%d-%H%M%S)"
      if jq -e --arg c "$HOOK_SCRIPT" \
           '[.hooks.Stop[]?.hooks[]? | select(.command == $c)] | length > 0' \
           "$SETTINGS" >/dev/null; then
        echo "    Stop hook already configured"
      else
        tmp="$(mktemp)"
        jq --arg c "$HOOK_SCRIPT" '
          .hooks //= {}
          | .hooks.Stop //= []
          | .hooks.Stop += [ { "hooks": [ { "type": "command", "command": $c, "timeout": 10 } ] } ]
        ' "$SETTINGS" > "$tmp"
        mv "$tmp" "$SETTINGS"
        echo "    Stop hook added to $SETTINGS (backup kept alongside)"
      fi
    fi
  fi
fi

echo
echo "==> done"
echo "    app:     $APP"
echo "    command: $NOTIFY_BIN"
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) echo "    note: add $BIN_DIR to your PATH to run 'notify' directly" ;;
esac
echo
echo "Send a test notification:"
echo "    \"$NOTIFY_BIN\" \"Claude Code\" \"hello\" \"notifications are working\""
echo
echo "If no banner appears, allow it in System Settings > Notifications > Claude Code."
