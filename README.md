# claude-notify

带 Claude Code 图标的 macOS 桌面通知。

专门解决一个问题：用 Claude Code 跑长任务时切到别的窗口，不知道什么时候跑完。
`osascript -e 'display notification'` 发的通知图标是 **Script Editor**，换不掉——
因为 macOS 通知的图标归属于发通知的那个 App。这个项目做了个最小的 `.app` 壳，
把 Claude Code 的图标装进去，通知就能带着正确图标出现。

```
┌─────────────────────────────────┐
│ [Claude 图标]  Claude Code      │
│                claude-notify 安装中 │
│                built 32 KB       │
└─────────────────────────────────┘
```

## 安装

需要 macOS 12+ 和 Xcode Command Line Tools（`xcode-select --install`）。

```bash
git clone https://github.com/zhishang-qi/claude-notify.git
cd claude-notify
./install.sh
```

安装脚本会：
1. 编译 `Sources/ClaudeNotify/main.swift`
2. 从本地已安装的 Claude Code 扩展里取图标，生成 `.icns`
3. 把 `ClaudeNotify.app` 放进 `~/Applications/`
4. 用 `lsregister` 注册到 LaunchServices
5. 把 `notify` 命令装进 `~/.local/bin`

首次运行会弹权限框，点允许。没弹出来就去 **系统设置 → 通知 → Claude Code** 手动打开。

## 用法

```bash
notify "标题" "副标题" "正文"

notify "Claude Code" "my-project" "构建完成，3 个测试通过"
```

三个参数都可选，只给一个就是标题。

## 接到 Claude Code 的 hook 上

让每次任务结束自动通知，在 `.claude/settings.json` 里加：

```json
{
  "hooks": {
    "Stop": [
      {
        "matcher": "",
        "hooks": [
          {
            "type": "command",
            "command": "notify 'Claude Code' \"$(basename $PWD)\" '任务完成'"
          }
        ]
      }
    ]
  }
}
```

`Stop` 是 Claude Code 每次回复结束时触发的钩子。同理可以挂 `Notification`
（需要你确认权限时提醒）。

## 为什么需要这么绕

三个坑，按踩到的顺序：

**1. `display notification` 不能指定图标。** AppleScript 的这个命令只有
`with title` / `subtitle` / `sound name`，没有图标参数。通知左侧那个图标是
发通知的进程所属 App 的图标，`osascript` 跑在 Script Editor 名下。

**2. 自己编个二进制还是不行。** 直接跑 `ClaudeNotify.app/Contents/MacOS/ClaudeNotify`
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
Sources/ClaudeNotify/main.swift   全部源码，约 80 行
```

## License

MIT
