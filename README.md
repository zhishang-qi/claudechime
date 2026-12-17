# claudechime

带 Claude Code 图标的 macOS 桌面通知。

专门解决一个问题：用 Claude Code 跑长任务时切到别的窗口，不知道什么时候跑完。
`osascript -e 'display notification'` 发的通知图标是 **Script Editor**，换不掉——
因为 macOS 通知的图标归属于发通知的那个 App。这个项目做了个最小的 `.app` 壳，
把 Claude Code 的图标装进去，通知就能带着正确图标出现。

**适用范围：CLI 版和 VS Code 插件版。** Claude Code 桌面端（Claude Desktop）本身就有
系统级通知，不需要这个项目；在桌面端里再挂这个 Stop hook 会重复提醒。
CLI 版在 iTerm2 / Ghostty / Kitty 里也自带通知，但图标是终端的；其它终端
（系统 Terminal、VS Code 集成终端等）则完全不提醒。这个项目把两种情况都统一成
带 Claude Code 图标的通知，顺手补上 VS Code 插件版的空缺。

```
┌─────────────────────────────────┐
│ [Claude 图标]  Claude Code      │
│                claudechime 安装中 │
│                built 32 KB       │
└─────────────────────────────────┘
```

## 安装

需要 macOS 12+ 和 Xcode Command Line Tools（`xcode-select --install`）。

```bash
git clone https://github.com/zhishang-qi/claudechime.git
cd claudechime
./install.sh
```

安装脚本会：
1. 编译 `Sources/ClaudeChime/main.swift`
2. 从本地已安装的 Claude Code 扩展里取图标，生成 `.icns`
3. 把 `ClaudeChime.app` 放进 `~/Applications/`
4. 用 `lsregister` 注册到 LaunchServices
5. 把 `notify` 命令装进 `~/.local/bin`
6. 生成 `~/.claude/notify-hook.sh`，并把 Stop hook **合并**进 `~/.claude/settings.json`

第 6 步是幂等的：已有的 `settings.json` 会先备份成 `settings.json.bak.<时间戳>`
再合并，不会覆盖你其他配置。如果你只想装 app 不要自动通知：

```bash
./install.sh --no-hook
```

依赖：[`jq`](https://jqlang.github.io/jq/)（写 hook 用）。没有 `jq` 时脚本会跳过
第 6 步并提示你手动添加。

首次运行会弹权限框，点允许。没弹出来就去 **系统设置 → 通知 → Claude Code** 手动打开。

## 交给 AI 一键装好

把仓库丢给 Claude Code 或任何能执行命令的 agent，直接发这段：

> 把 https://github.com/zhishang-qi/claudechime 克隆到本地，进入目录执行
> `./install.sh`，把输出贴给我。如果提示缺 `jq`，先装 `jq` 再重跑一次。
> 最后运行 `~/.local/bin/notify "Claude Code" "test" "通知测试"`，确认能弹出横幅。

`install.sh` 一次做完所有步骤：编译、取图标、注册 LaunchServices、装命令、
写 Stop hook、合并 settings.json。**不需要**再手工改配置。

重复执行是幂等的：不会重复添加 hook，也不会覆盖 `settings.json` 里的其他内容
——每次修改前都会备份成 `settings.json.bak.<时间戳>`。

## 用法

```bash
notify "标题" "副标题" "正文"

notify "Claude Code" "my-project" "构建完成，3 个测试通过"
```

三个参数都可选，只给一个就是标题。

## 自动通知

`install.sh` 默认已经装好了。每次 Claude Code 结束一轮回复，你会收到：

| 位置 | 内容 |
|---|---|
| 标题 | `Claude Code` |
| 副标题 | 当前目录名，比如 `my-project` |
| 正文 | 这段回复的摘要（剥掉 markdown、压成单行、超过 200 字符截断） |

正文来自 hook 输入里的 `transcript_path`：从会话记录中取**最后一个包含文本块的
assistant 条目**。注意不能直接取最后一条 assistant —— 那一轮往往只有工具调用、
没有正文。

改成别的内容就编辑 `~/.claude/notify-hook.sh`。想临时关掉，用 `/hooks`
禁用即可，或者：

```bash
./uninstall.sh
```

**手动配置。** 如果安装时没有 `jq`，或者你想自己写 hook，在
`~/.claude/settings.json` 里加：

```json
{
  "hooks": {
    "Stop": [
      {
        "hooks": [
          { "type": "command", "command": "$HOME/.claude/notify-hook.sh", "timeout": 10 }
        ]
      }
    ]
  }
}
```

`Stop` 在每次回复结束时触发。同理可以挂 `Notification`（需要你确认权限时提醒）。

## 为什么需要这么绕

三个坑，按踩到的顺序：

**1. `display notification` 不能指定图标。** AppleScript 的这个命令只有
`with title` / `subtitle` / `sound name`，没有图标参数。通知左侧那个图标是
发通知的进程所属 App 的图标，`osascript` 跑在 Script Editor 名下。

**2. 自己编个二进制还是不行。** 直接跑 `ClaudeChime.app/Contents/MacOS/ClaudeChime`
会得到 `UNErrorDomain Code=1 "Notifications are not allowed for this application"`。
macOS 只认通过 LaunchServices 启动的 App。

**3. 注册一次就好。** `lsregister -f YourApp.app` 让系统认识这个 bundle，
之后就能用 `open -a` 启动它，权限弹窗才会出现。安装脚本里做了这一步。

## 关于图标

仓库里**不含** Anthropic 的 logo。`build.sh` 在编译时从你本地装的
Claude Code 扩展（`~/.vscode/extensions/anthropic.claude-code-*/resources/claude-logo.png`）
里读，找不到就退回系统通用图标。Claude 的图形标识属于 Anthropic，
这个项目只是本地复用你已经装好的东西。

## 卸载

```bash
./uninstall.sh
```

## 文件

```
build.sh                          编译 + 打包 .app
install.sh                        安装到 ~/Applications
uninstall.sh                      清理
bin/notify                        命令包装
Sources/ClaudeChime/main.swift   全部源码，约 80 行
```

## License

MIT
