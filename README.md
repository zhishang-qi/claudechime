# claudechime

带 Claude Code 图标的 macOS 桌面通知。

专门解决两个场景：

1. **VS Code 插件版和 CLI 版默认不带桌面通知。** 跑长任务时切到别的窗口，不知道什么时候跑完。
2. **用 hook 自己发通知，默认也没有 Claude 图标。** 常见做法是
   `osascript -e 'display notification'`，发出来的图标是 **Script Editor**，换不掉——
   因为 macOS 通知的图标归属于发通知的那个 App。这个项目做了个最小的 `.app` 壳，
   把 Claude Code 的图标装进去，通知就能带着正确图标出现。

**不在范围内：** Claude Code 桌面端（Claude Desktop）本身就有系统级通知，不需要这个项目；
在桌面端里再挂这个 Stop hook 会重复提醒。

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

## 点击通知

点击一条通知后，这条通知会从通知中心移除，并尽量跳回发起它的会话和窗口：

- **VS Code 扩展**（以及装了 Claude Code 扩展的 Cursor / Windsurf 等）：
  通过 `vscode://anthropic.claude-code/open?session=<session_id>&windowId=<N>`
  在对应窗口打开对应会话。`windowId` 由 VS Code 的 URL 路由用来把链接投递给
  指定窗口，所以多窗口时不会跳到别的窗口。
  随后再发一个「打开已打开文件夹」的 AppleEvent（等同
  `open -a "Visual Studio Code" <项目目录>`），让该窗口自身获得焦点并切到前台。
  这条路径约 0.1–0.2 秒，不需要 Node CLI，也不需要辅助功能权限。
- **VS Code 集成终端里的 CLI**：只激活 VS Code 窗口（CLI 会话没有扩展面板，
  发会话链接可能会投到别的窗口）。
- **Terminal.app / iTerm2**：按 `tty` 选中对应的标签页并激活窗口。首次使用会
  弹一次「允许控制 Terminal / iTerm2」的自动化授权；拒绝授权时退化为只激活窗口。
- **其他终端**：激活发起通知的应用窗口。

### 元数据是怎么来的

hook 在发通知时顺手采集，随通知的 `userInfo` 一起保存，点击时读取：

| 字段 | 来源 |
|---|---|
| `session_id` / `cwd` | hook 输入 JSON |
| `tty` | `ps -o tty= -p $$`（CLI 场景定位终端标签页） |
| `entrypoint` | `CLAUDE_CODE_ENTRYPOINT`（`claude-vscode` 表示扩展会话） |
| `bundle_id` / `term_program` | `__CFBundleIdentifier` / `TERM_PROGRAM` |
| `window_id` | 从 hook 的祖先进程找到 VS Code 扩展宿主，用 `lsof` 读它打开的 `.../logs/<session>/window<N>/exthost/exthost.log`，这个 `N` 就是窗口号 |

聚焦窗口前会读一下编辑器的
`~/Library/Application Support/<App>/User/globalStorage/storage.json`，
确认 `cwd` 确实是某个已打开窗口的文件夹，避免把没打开的目录当成新窗口打开。
已知限制：如果同一个文件夹在两个窗口里同时打开、或者使用多根工作区
（`.code-workspace`）/ 自定义 `--user-data-dir`，会话仍会在正确窗口通过 URL 打开，
但聚焦窗口这一步可能被跳过或落到先匹配到的那个窗口。

手动运行 `notify "标题" "副标题" "正文"` 时不带会话信息，点击只会移除该通知。

`ClaudeChime.app` 平时作为一个没有 Dock 图标的后台进程常驻（`LSUIElement`），
等点击事件；请求通过 `~/.claudechime/inbox/` 里的临时文件传给它，所以点击通知
不会再多开一个实例、也不会再弹出空通知。重新安装时它会被停掉，下一次 `notify`
会自动重新拉起；从 inbox 启动且没有请求时，它也会在几秒后自动退出。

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

**4. 点击通知会拉起 App。** 如果发完通知就退出，点击通知时系统会再启动一个
不带参数的实例；旧版会拿默认参数再发一条空通知。现在 App 常驻后台并设置
`UNUserNotificationCenterDelegate`，在 `didReceive` 里移除通知并执行跳转；
没有请求的空启动也不会再发通知。

**5. 多窗口跳转要两层配合。** `vscode://` 链接只负责把会话打开在带
`windowId` 的那个窗口，VS Code 不会顺便把窗口切到前台；还需要给它一个
「打开已打开文件夹」的请求，VS Code 才会对匹配的窗口调用 `focus()`。
一开始用 `code <目录>` CLI 做这件事，但 Node CLI 启动要 1 秒多，后来改成
直接发 AppleEvent，降到约 0.1–0.2 秒。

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
install.sh                        安装到 ~/Applications（会停掉旧实例、清空 inbox）
uninstall.sh                      清理
bin/notify                        命令包装：写请求到 inbox 并唤醒 App
hooks/notify-hook.sh              Stop hook：提取回复摘要与会话元数据
Sources/ClaudeChime/main.swift   全部源码：常驻发通知、点击路由与窗口聚焦
```

## License

MIT
