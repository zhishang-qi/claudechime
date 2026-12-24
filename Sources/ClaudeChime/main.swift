import AppKit
import Foundation
import UserNotifications

// claudechime — 发送带自定义图标的 macOS 通知，并在点击通知时回到对应会话
//
// 两种用法：
//   1. `notify` 把请求写进 ~/.claudechime/inbox/<id>.req 再启动本 App；
//      本 App 常驻后台（LSUIElement），监听 inbox，发出通知并处理点击。
//   2. 兼容旧用法：ClaudeChime "标题" "副标题" "正文" 直接发一条通知。
//
// 点击通知时会移除该通知并跳回对应的 VS Code 会话 / 终端标签页。

let home = NSHomeDirectory()
let inboxDir = home + "/.claudechime/inbox"
let logPath = home + "/.claudechime.log"

func log(_ msg: String) {
    let stamp = ISO8601DateFormatter().string(from: Date())
    guard let data = "\(stamp) \(msg)\n".data(using: .utf8) else { return }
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

// ---------------------------------------------------------------- request

let metaKeys = [
    "session_id", "cwd", "tty", "entrypoint", "bundle_id",
    "term_program", "iterm_session_id", "term_session_id", "vscode_pid",
    "window_id",
]

struct NotifyRequest {
    let id: String
    let title: String
    let subtitle: String
    let body: String
    let meta: [String: String]
}

func decodeB64(_ s: String) -> String {
    guard !s.isEmpty, let data = Data(base64Encoded: s) else { return "" }
    return String(data: data, encoding: .utf8) ?? ""
}

func parseRequest(at url: URL) -> NotifyRequest? {
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
    var fields: [String: String] = [:]
    for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
        guard let eq = line.firstIndex(of: "=") else { continue }
        let key = String(line[..<eq])
        fields[key] = decodeB64(String(line[line.index(after: eq)...]))
    }
    var meta: [String: String] = [:]
    for key in metaKeys {
        if let value = fields[key], !value.isEmpty { meta[key] = value }
    }
    let title = fields["title"] ?? ""
    return NotifyRequest(
        id: url.deletingPathExtension().lastPathComponent,
        title: title.isEmpty ? "Claude Code" : title,
        subtitle: fields["subtitle"] ?? "",
        body: fields["body"] ?? "",
        meta: meta
    )
}

// ---------------------------------------------------------------- routing

let terminalScript = """
on run argv
  set targetTTY to item 1 of argv
  tell application "Terminal"
    repeat with w in windows
      repeat with t in tabs of w
        try
          if (tty of t) is targetTTY then
            set selected tab of w to t
            set index of w to 1
            activate
            return true
          end if
        end try
      end repeat
    end repeat
    activate
  end tell
end run
"""

let itermScript = """
on run argv
  set targetTTY to item 1 of argv
  set targetID to item 2 of argv
  set targetUUID to item 3 of argv
  tell application "iTerm2"
    repeat with w in windows
      repeat with t in tabs of w
        repeat with s in sessions of t
          try
            set sid to (id of s) as text
            if (tty of s) is targetTTY or sid is targetID or sid is targetUUID then
              set selected tab of w to t
              set index of w to 1
              activate
              return true
            end if
          end try
        end repeat
      end repeat
    end repeat
    activate
  end tell
end run
"""

func editorScheme(for bundleId: String) -> String? {
    switch bundleId {
    case "com.microsoft.VSCode": return "vscode"
    case "com.microsoft.VSCodeInsiders": return "vscode-insiders"
    case "com.todesktop.230313mzl4w4u92": return "cursor"
    case "com.exafunction.windsurf": return "windsurf"
    case "com.vscodium": return "vscodium"
    default: return nil
    }
}

func editorURL(scheme: String, sessionId: String, windowId: String) -> URL? {
    var comps = URLComponents()
    comps.scheme = scheme
    comps.host = "anthropic.claude-code"
    comps.path = "/open"
    var items = [URLQueryItem(name: "session", value: sessionId)]
    // VS Code 的 URLHandlerRouter 按 windowId 把 URI 投递到指定窗口
    if !windowId.isEmpty, windowId.allSatisfy({ $0.isNumber }) {
        items.append(URLQueryItem(name: "windowId", value: windowId))
    }
    comps.queryItems = items
    return comps.url
}

func runOsascript(_ script: String, arguments: [String]) -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    p.arguments = ["-e", script] + arguments
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return false }
    p.waitUntilExit()
    return p.terminationStatus == 0
}

func editorSupportDir(for bundleId: String) -> String? {
    switch bundleId {
    case "com.microsoft.VSCode": return "Code"
    case "com.microsoft.VSCodeInsiders": return "Code - Insiders"
    case "com.todesktop.230313mzl4w4u92": return "Cursor"
    case "com.exafunction.windsurf": return "Windsurf"
    case "com.vscodium": return "VSCodium"
    default: return nil
    }
}

// 读 VS Code 的 windowsState，确认 cwd 确实是某个已打开窗口的文件夹。
// 这样下面发“打开文件夹” AppleEvent 时只会聚焦已有窗口，不会新开窗口。
func isOpenEditorFolder(cwd: String, bundleId: String) -> Bool {
    guard let dir = editorSupportDir(for: bundleId) else { return false }
    let path = home + "/Library/Application Support/\(dir)/User/globalStorage/storage.json"
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
          let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let state = root["windowsState"] as? [String: Any],
          let opened = state["openedWindows"] as? [[String: Any]] else { return false }
    let target = URL(fileURLWithPath: cwd).standardizedFileURL.path
    for window in opened {
        guard let folder = window["folder"] as? String,
              let url = URL(string: folder), url.isFileURL,
              url.standardizedFileURL.path == target else { continue }
        return true
    }
    return false
}

// 让目标编辑器窗口获得焦点并切到前台。
// 直接发送 open-documents AppleEvent（等同 `open -a <编辑器> <文件夹>`）：
// VS Code 会把它交给已经打开该文件夹的窗口并调用 focus()，无需 Node CLI，
// 也不依赖辅助功能权限，耗时约 0.1–0.2s。
func focusEditorWindow(bundleId: String, windowId: String, cwd: String) {
    guard !windowId.isEmpty, !cwd.isEmpty else { return }
    let target = URL(fileURLWithPath: cwd).standardizedFileURL
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: target.path, isDirectory: &isDir),
          isDir.boolValue else { return }
    guard isOpenEditorFolder(cwd: target.path, bundleId: bundleId) else {
        log("FOCUS skip not an opened folder: \(cwd) bundle=\(bundleId)")
        return
    }
    let appURL = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first?.bundleURL
        ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)
    guard let appURL = appURL else {
        log("FOCUS app not found bundle=\(bundleId)")
        return
    }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = true
    NSWorkspace.shared.open([target], withApplicationAt: appURL, configuration: config) { _, error in
        if let error = error {
            log("FOCUS error: \(error.localizedDescription)")
        } else {
            log("FOCUS \(cwd) windowId=\(windowId)")
        }
    }
}

func activateBundle(_ bundleId: String) {
    guard !bundleId.isEmpty else { return }
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
    if let app = apps.first {
        app.activate(options: [.activateAllWindows])
    } else {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-b", bundleId]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }
}

func route(meta: [String: String]) {
    let sessionId = meta["session_id"] ?? ""
    let entrypoint = meta["entrypoint"] ?? ""
    let bundleId = meta["bundle_id"] ?? ""
    let termProgram = meta["term_program"] ?? ""
    let tty = meta["tty"] ?? ""
    let itermSessionId = meta["iterm_session_id"] ?? ""
    let windowId = meta["window_id"] ?? ""

    log("ROUTE session=\(sessionId) entrypoint=\(entrypoint) bundle=\(bundleId) term=\(termProgram) tty=\(tty) windowId=\(windowId)")

    // VS Code / Cursor / Windsurf 等
    if entrypoint == "claude-vscode" || termProgram == "vscode" || editorScheme(for: bundleId) != nil {
        let scheme = editorScheme(for: bundleId) ?? "vscode"
        let targetBundle = bundleId.isEmpty ? "com.microsoft.VSCode" : bundleId
        let cwd = meta["cwd"] ?? ""
        // 只有扩展发起的会话才有对应的会话面板；集成终端里的 CLI 只激活编辑器
        if entrypoint == "claude-vscode" || !windowId.isEmpty {
            if !sessionId.isEmpty,
               let url = editorURL(scheme: scheme, sessionId: sessionId, windowId: windowId) {
                log("OPEN \(url.absoluteString)")
                if NSWorkspace.shared.open(url) {
                    // URL 只负责在目标窗口里打开会话；同时让目标窗口本身获得焦点
                    focusEditorWindow(bundleId: targetBundle, windowId: windowId, cwd: cwd)
                    return
                }
            }
        }
        activateBundle(targetBundle)
        if !windowId.isEmpty {
            focusEditorWindow(bundleId: targetBundle, windowId: windowId, cwd: cwd)
        }
        return
    }

    // Terminal.app：按 tty 选中对应标签页
    if bundleId == "com.apple.Terminal" || termProgram == "Apple_Terminal" {
        if tty.hasPrefix("/dev/"), runOsascript(terminalScript, arguments: [tty]) { return }
        activateBundle("com.apple.Terminal")
        return
    }

    // iTerm2：按 tty / session id 选中对应标签页
    if bundleId == "com.googlecode.iterm2" || termProgram == "iTerm.app" {
        if tty.hasPrefix("/dev/") || !itermSessionId.isEmpty {
            let uuid = itermSessionId.split(separator: ":").last.map(String.init) ?? ""
            if runOsascript(itermScript, arguments: [tty, itermSessionId, uuid]) { return }
        }
        activateBundle("com.googlecode.iterm2")
        return
    }

    if !bundleId.isEmpty {
        activateBundle(bundleId)
        return
    }

    switch termProgram {
    case "WezTerm": activateBundle("com.github.wez.wezterm")
    case "ghostty": activateBundle("com.mitchellh.ghostty")
    case "kitty": activateBundle("net.kovidgoyal.kitty")
    case "tmux": activateBundle("com.apple.Terminal")
    default: break
    }
}

// ---------------------------------------------------------------- notifications

let notificationCenter = UNUserNotificationCenter.current()

func postNotification(_ req: NotifyRequest) {
    notificationCenter.requestAuthorization(options: [.alert, .sound]) { granted, error in
        if let error = error {
            log("FAIL authorization error: \(error.localizedDescription)")
            return
        }
        guard granted else {
            log("FAIL notifications are not allowed for ClaudeChime.app")
            return
        }

        let content = UNMutableNotificationContent()
        content.title = req.title
        if !req.subtitle.isEmpty { content.subtitle = req.subtitle }
        content.body = req.body
        content.sound = .default
        content.userInfo = req.meta
        if let sid = req.meta["session_id"], !sid.isEmpty {
            content.threadIdentifier = sid
        }

        let request = UNNotificationRequest(identifier: req.id, content: content, trigger: nil)
        notificationCenter.add(request) { error in
            if let error = error {
                log("FAIL could not post: \(error.localizedDescription)")
            } else {
                log("OK \(req.title) | \(req.subtitle) | \(req.body)")
            }
        }
    }
}

final class ChimeDelegate: NSObject, UNUserNotificationCenterDelegate {
    var handledClick = false
    var didProcessAnyRequest = false

    // App 在前台时也显示横幅
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }

    // 点击通知：移除这条通知并跳到对应会话
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let request = response.notification.request
        center.removeDeliveredNotifications(withIdentifiers: [request.identifier])

        if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            handledClick = true
            log("CLICK \(request.identifier) | \(request.content.title) | \(request.content.subtitle)")
            var meta: [String: String] = [:]
            for (k, v) in request.content.userInfo {
                if let ks = k as? String, let vs = v as? String { meta[ks] = vs }
            }
            route(meta: meta)
        } else {
            log("DISMISS \(request.identifier) \(response.actionIdentifier)")
        }
        completionHandler()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let chime = ChimeDelegate()
    let directArgs: [String]
    var inboxTimer: Timer?
    var startupTimer: Timer?

    init(directArgs: [String]) {
        self.directArgs = directArgs
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        notificationCenter.delegate = chime

        // 兼容旧用法：直接带参数启动时发一条通知
        if !directArgs.isEmpty {
            var meta: [String: String] = [:]
            let env = ProcessInfo.processInfo.environment
            let map = [
                "session_id": env["CLAUDE_CHIME_SESSION_ID"],
                "tty": env["CLAUDE_CHIME_TTY"],
                "entrypoint": env["CLAUDE_CODE_ENTRYPOINT"],
                "bundle_id": env["__CFBundleIdentifier"],
                "term_program": env["TERM_PROGRAM"],
                "iterm_session_id": env["ITERM_SESSION_ID"],
                "window_id": env["CLAUDE_CHIME_WINDOW_ID"],
            ]
            for (k, v) in map where !(v ?? "").isEmpty { meta[k] = v! }
            let req = NotifyRequest(
                id: UUID().uuidString,
                title: directArgs[0],
                subtitle: directArgs.count > 1 ? directArgs[1] : "",
                body: directArgs.count > 2 ? directArgs[2] : "",
                meta: meta
            )
            chime.didProcessAnyRequest = true
            postNotification(req)
        }

        scanInbox()

        inboxTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            self?.scanInbox()
        }

        // 没有待处理请求、也不是被通知点击拉起时，等几秒后退出
        startupTimer = Timer.scheduledTimer(withTimeInterval: 8.0, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            if !self.chime.didProcessAnyRequest && !self.chime.handledClick {
                log("IDLE exit")
                NSApp.terminate(nil)
            }
        }
    }

    func scanInbox() {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: inboxDir) else { return }
        for name in names.sorted() where name.hasSuffix(".req") {
            let url = URL(fileURLWithPath: inboxDir).appendingPathComponent(name)
            guard let req = parseRequest(at: url) else {
                try? fm.removeItem(at: url)
                continue
            }
            try? fm.removeItem(at: url)
            chime.didProcessAnyRequest = true
            startupTimer?.invalidate()
            startupTimer = nil
            postNotification(req)
        }
    }
}

// ---------------------------------------------------------------- main

let cliArgs = Array(CommandLine.arguments.dropFirst())

if cliArgs.contains("-h") || cliArgs.contains("--help") {
    print("""
    usage: ClaudeChime [title] [subtitle] [body]

      ClaudeChime "Claude Code" "my-project" "Task complete"

    Normally launched without arguments via `notify`, which drops a request in
    ~/.claudechime/inbox. The app stays in the background, posts notifications
    and, when one is clicked, removes it and jumps back to the matching
    VS Code session or terminal tab.
    """)
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let appDelegate = AppDelegate(directArgs: cliArgs)
app.delegate = appDelegate
app.run()
