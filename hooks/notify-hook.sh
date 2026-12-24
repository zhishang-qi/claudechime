#!/bin/bash
# Claude Code Stop hook — 结束时发一条带回复摘要的 macOS 通知。
#
# 由 install.sh 生成：__NOTIFY_BIN__ 会被替换成实际安装路径。
# 从 stdin 读取 hook 输入 JSON，取 transcript_path 和 cwd。

MAX_LEN=200
NOTIFY_BIN="__NOTIFY_BIN__"

payload="$(cat)"
session="$(printf '%s' "$payload" | jq -r '.session_id // empty' 2>/dev/null)"
transcript="$(printf '%s' "$payload" | jq -r '.transcript_path // empty' 2>/dev/null)"
cwd="$(printf '%s' "$payload" | jq -r '.cwd // empty' 2>/dev/null)"

[ -n "$cwd" ] || cwd="$PWD"
project="$(basename "$cwd")"

# 当前终端设备（CLI 场景用于点击通知后定位到对应标签页；VS Code 扩展里通常是 ??）
tty="$(ps -o tty= -p $$ 2>/dev/null | tr -d ' ')"
case "$tty" in
  ""|"??"|"-") tty="" ;;
  /dev/*) ;;
  *) tty="/dev/$tty" ;;
esac

# VS Code 多窗口时，从祖先里的扩展宿主进程找出本窗口的 windowId。
# 扩展宿主的 exthost.log 打开在 .../logs/<session>/window<N>/exthost/ 下，
# 这个 N 就是 vscode://...&windowId=N 使用的窗口号。
find_window_id() {
  local pid="${1:-$$}" depth=0 cmd wid
  while [ "$depth" -lt 10 ] && [ -n "$pid" ] && [ "$pid" != "0" ] && [ "$pid" != "1" ]; do
    cmd="$(ps -o command= -p "$pid" 2>/dev/null)"
    case "$cmd" in
      *"Helper (Plugin)"*)
        wid="$(lsof -p "$pid" -Fn 2>/dev/null | grep -oE 'window[0-9]+/exthost' | head -1 | grep -oE '[0-9]+')"
        [ -n "$wid" ] && { printf '%s' "$wid"; return 0; }
        ;;
    esac
    pid="$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')"
    depth=$((depth+1))
  done
}

window_id="$(find_window_id $$)"

body="任务完成"
if [ -n "$transcript" ] && [ -f "$transcript" ]; then
  # 注意：最后一个 assistant 条目可能只含工具调用、没有正文，
  # 所以要取「最后一个含文本块的 assistant」。
  text="$(
    jq -rs '
      map(select(.type == "assistant"))
      | map(select(.message.content | any(.type == "text")))
      | last
      | .message.content
      | map(select(.type == "text") | .text)
      | join(" ")
    ' "$transcript" 2>/dev/null
  )"
  if [ -n "$text" ] && [ "$text" != "null" ]; then
    text="$(printf '%s' "$text" | tr '\n\t' '  ' | sed -E 's/[[:space:]]+/ /g; s/^ //; s/ $//; s/[*_`#]+//g')"
    if [ "${#text}" -gt "$MAX_LEN" ]; then
      text="$(printf '%s' "$text" | cut -c1-$((MAX_LEN-1)))…"
    fi
    [ -n "$text" ] && body="$text"
  fi
fi

CLAUDE_CHIME_SESSION_ID="$session" CLAUDE_CHIME_CWD="$cwd" CLAUDE_CHIME_TTY="$tty" \
  CLAUDE_CHIME_WINDOW_ID="$window_id" \
  "$NOTIFY_BIN" "Claude Code" "$project" "$body" 2>/dev/null || true
exit 0
