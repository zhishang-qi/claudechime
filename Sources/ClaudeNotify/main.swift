import Foundation
import UserNotifications

// claude-notify — 发送带自定义图标的 macOS 通知
// 用法: claude-notify "标题" "副标题" "正文"

let args = Array(CommandLine.arguments.dropFirst())

if args.contains("-h") || args.contains("--help") {
    print("""
    usage: claude-notify [title] [subtitle] [body]

      claude-notify "Claude Code" "my-project" "Task complete"

    Notes:
      The notification is posted by ClaudeNotify.app, so the banner shows the
      app icon and name. The app must be launched through LaunchServices
      (`open -a`), which the bundled `bin/notify` wrapper takes care of.
    """)
    exit(0)
}

let title    = args.count > 0 ? args[0] : "Claude Code"
let subtitle = args.count > 1 ? args[1] : ""
let body     = args.count > 2 ? args[2] : ""

let logPath = NSHomeDirectory() + "/.claude-notify.log"

func log(_ msg: String) {
    guard let data = (msg + "\n").data(using: .utf8) else { return }
    if let h = FileHandle(forWritingAtPath: logPath) {
        h.seekToEndOfFile()
        h.write(data)
        try? h.close()
    } else {
        try? data.write(to: URL(fileURLWithPath: logPath))
    }
}

func fail(_ code: Int32, _ msg: String) -> Never {
    log("FAIL \(msg)")
    FileHandle.standardError.write((msg + "\n").data(using: .utf8)!)
    exit(code)
}

let center = UNUserNotificationCenter.current()

center.requestAuthorization(options: [.alert, .sound]) { granted, error in
    if let error = error { fail(1, "authorization error: \(error.localizedDescription)") }
    guard granted else {
        fail(2, """
        notifications are not allowed for ClaudeNotify.app.
        Open System Settings > Notifications > Claude Code and enable them.
        """)
    }

    let content = UNMutableNotificationContent()
    content.title = title
    if !subtitle.isEmpty { content.subtitle = subtitle }
    content.body = body
    content.sound = .default

    let request = UNNotificationRequest(
        identifier: UUID().uuidString,
        content: content,
        trigger: nil
    )

    center.add(request) { error in
        if let error = error { fail(1, "could not post: \(error.localizedDescription)") }
        log("OK \(title) | \(subtitle) | \(body)")
        // 留一点时间让通知中心完成投递
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { exit(0) }
    }
}

RunLoop.main.run()
