#!/usr/bin/env bash
# 安装: 编译并把 app 放到 ~/Applications, 把 notify 命令放进 PATH
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="$HOME/Applications"
APP="$DEST/ClaudeNotify.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

"$ROOT/build.sh"

echo "==> installing to $APP"
mkdir -p "$DEST"
rm -rf "$APP"
cp -R "$ROOT/build/ClaudeNotify.app" "$APP"

# 向 LaunchServices 注册，这样通知才会以 ClaudeNotify.app 的身份出现
"$LSREGISTER" -f "$APP" 2>/dev/null || true

# 装命令
BIN_DIR="${PREFIX:-$HOME/.local/bin}"
mkdir -p "$BIN_DIR"
install -m 755 "$ROOT/bin/notify" "$BIN_DIR/notify"

echo
echo "==> done"
echo "    app:     $APP"
echo "    command: $BIN_DIR/notify"
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) echo "    note: add $BIN_DIR to your PATH to use 'notify' directly" ;;
esac
echo
echo "First run will prompt for notification permission — allow it, then send a test:"
echo "    notify \"Claude Code\" \"hello\" \"notifications are working\""
