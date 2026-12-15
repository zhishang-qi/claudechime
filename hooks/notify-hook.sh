#!/bin/bash
# Claude Code Stop hook — 结束时发一条带回复摘要的 macOS 通知。
#
# 由 install.sh 生成：__NOTIFY_BIN__ 会被替换成实际安装路径。
# 从 stdin 读取 hook 输入 JSON，取 transcript_path 和 cwd。

MAX_LEN=200
NOTIFY_BIN="__NOTIFY_BIN__"

payload="$(cat)"
transcript="$(printf '%s' "$payload" | jq -r '.transcript_path // empty' 2>/dev/null)"
cwd="$(printf '%s' "$payload" | jq -r '.cwd // empty' 2>/dev/null)"

[ -n "$cwd" ] || cwd="$PWD"
project="$(basename "$cwd")"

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

"$NOTIFY_BIN" "Claude Code" "$project" "$body" 2>/dev/null || true
exit 0
