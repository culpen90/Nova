import AppKit
import NovaCore

struct Outcome {
    var text: String
    var context: Qwen.Context = .action
    var selection: String?
}

struct Target {
    let pid: pid_t
    let name: String
    let id: String?
    // Only an app opened by this request can override the default browser.
    let openedApp: URL?

    init(_ app: NSRunningApplication, openedApp: URL? = nil) {
        pid = app.processIdentifier
        name = app.localizedName ?? "Active app"
        id = app.bundleIdentifier
        self.openedApp = openedApp
    }
}

@MainActor
final class Desktop {
    let overlay = Overlay()
    var visualSearch = false
    private struct PointedControl {
        let target: Target
        let label: String
        let revision: UUID
    }
    private var lastPoint: PointedControl?

    /// Resolve a conversational reference before presenting the review so a
    /// user will always see the actual label. OCR and coordinates never qualify.
    func followUp(_ action: Action, target: Target?) throws -> Action {
        guard [.point, .click, .box, .circle, .underline].contains(action.verb),
              ["it","that","this","that one","this one"].contains(action.value.lowercased()) else { return action }
        guard let lastPoint, lastPoint.revision == overlay.revision,
              lastPoint.target.pid == target?.pid, lastPoint.target.id == target?.id else {
            throw NovaError("Please name the control, or point to it in the same app first.")
        }
        return Action(action.verb, lastPoint.label)
    }

    var controls: [String: () -> CGRect?] = [:]
    func ownTarget(_ name: String) -> CGRect? {
        let key = name.lowercased().removing(#"^nova[’'s ]+"#).comparableName
        let aliases = ["mic": "microphone", "voice": "microphone", "voicechat": "microphone",
                       "pen": "drawing", "draw": "drawing", "sendmessage":"send"]
        guard NSApp.isActive || name.lowercased().hasPrefix("nova") else { return nil }
        return controls[aliases[key] ?? key]?()
    }
    private var workspace: NSWorkspace { .shared }
    private(set) var lastApp: Target?
    private var activation: NSObjectProtocol?

    init() {
        if let current = workspace.frontmostApplication { track(current) }
        activation = workspace.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main) { [weak self] notification in
            if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                MainActor.assumeIsolated { self?.track(app) }
            }
        }
    }
    deinit {
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
    }

    private func track(_ app: NSRunningApplication) {
        if app.activationPolicy == .regular && app.processIdentifier != getpid() { lastApp = Target(app) }
    }

    func target() -> Target? {
        if let current = workspace.frontmostApplication { track(current) }
        return lastApp
    }

    private static let webAddress = URL(string: "https://example.com")!

    static func requestedBrowser(for openedApp: URL?) -> URL? {
        guard let path = openedApp?.resolvingSymlinksInPath().path else { return nil }
        return NSWorkspace.shared.urlsForApplications(toOpen: webAddress).first {
            $0.resolvingSymlinksInPath().path == path
        }
    }

    static func site(_ raw: String) throws -> URL {
        let input = raw.contains("://") ? raw : "https://" + raw
        guard !raw.contains(where: \.isWhitespace),
              let parts = URLComponents(string: input), ["http","https"].contains(parts.scheme?.lowercased() ?? ""),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil, let url = parts.url else {
            throw NovaError("Use a web address starting with https:// or http://.")
        }
        return url
    }

    static func installedApp(_ name: String) throws -> URL {
        let aliases = ["chrome":"googlechrome", "google":"googlechrome", "settings":"systemsettings",
                       "systempreferences":"systemsettings", "texteditor":"textedit", "calc":"calculator",
                       "appstore":"appstore", "applemusic":"music", "vscode":"visualstudiocode",
                       "webbrowser":"safari", "browser":"safari", "email":"mail"]
        let key = aliases[name.comparableName] ?? name.comparableName
        if key == "finder" { return URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app") }
        // A browser may live outside /Applications or have a hidden link there, as Safari does.
        let browsers = ["googlechrome": "com.google.Chrome", "safari": "com.apple.Safari"]
        if let id = browsers[key], let browser = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return browser
        }
        let paths = ["/System/Applications", "/System/Applications/Utilities", "/Applications", "/Applications/Utilities",
                     NSHomeDirectory() + "/Applications"]
        for path in paths {
            let dir = URL(fileURLWithPath: path)
            let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil,
                                                                     options: [.skipsHiddenFiles])) ?? []
            if let app = urls.first(where: { $0.pathExtension == "app" && $0.deletingPathExtension().lastPathComponent.comparableName == key }) {
                guard Bundle(url: app)?.bundleIdentifier != Bundle.main.bundleIdentifier else {
                    throw NovaError("Nova is already running.")
                }
                return app
            }
        }
        throw NovaError("I couldn’t find an installed app called “\(name)”. Try its full name.")
    }

    func activate(_ target: Target) async throws {
        try DesktopSession.requireUnlocked()
        guard let app = NSRunningApplication(processIdentifier: target.pid),
              app.bundleIdentifier == target.id, !app.isTerminated else {
            throw NovaError("The target app has closed.")
        }
        if !app.isActive {
            _ = app.activate(options: [])
            for _ in 0..<20 {
                try await Task.sleep(for: .milliseconds(50))
                if app.isActive { break }
            }
        }
        try checkFront(target)
    }

    private func checkFront(_ target: Target) throws {
        try DesktopSession.requireUnlocked()
        try Task.checkCancellation()
        guard workspace.frontmostApplication?.processIdentifier == target.pid else {
            throw NovaError("Focus changed. Switch back to \(target.name) and try again.")
        }
    }

    func guide(_ goal: String, target: Target?, model: Qwen) async throws -> Outcome {
        guard let target, let primary = NSScreen.screens.first else {
            throw NovaError("Switch to the app you’d like help with first.")
        }
        guard AX.trusted else { throw NovaError("Allow Accessibility in Settings to point out controls in other apps.") }
        try await activate(target)
        let items = try await inspect(target, height: primary.frame.height).filter(\.pressable)
        guard let label = try await model.suggestLabel(for: goal, labels: items.map(\.name)),
              let candidate = try AX.match(label, in: items, click: true) else {
            throw NovaError("I couldn’t identify a relevant button. Try “List the buttons” or point to a named control.")
        }
        try checkFront(target)
        guard let frame = AX.frame(candidate.element, height: primary.frame.height),
              let screen = NSScreen.screens.first(where: { $0.frame.contains(frame.centerPoint) }) else {
            throw NovaError("The control moved out of view. Please try again.")
        }
        overlay.annotate(Mark.pointer(frame, screen: screen.frame), append: false)
        lastPoint = PointedControl(target: target, label: candidate.name, revision: overlay.revision)
        return Outcome(text: "Try “\(label)” in \(target.name).", context: .info)
    }

    func run(_ action: Action, target: inout Target?, appendMark: Bool) async throws -> Outcome {
        try Task.checkCancellation()
        try DesktopSession.requireUnlocked()
        let value = action.value
        switch action.verb {
        case .app:
            let url: URL
            if ["browser", "webbrowser", "defaultbrowser"].contains(value.comparableName),
               let browser = workspace.urlForApplication(toOpen: Self.webAddress) {
                url = browser
            } else { url = try Self.installedApp(value) }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            let launched = try await workspace.openApplication(at: url, configuration: config)
            target = Target(launched, openedApp: url)
            track(launched)
            return Outcome(text: "Opened \(target?.name ?? value).")
        case .folder:
            let names = ["downloads":"Downloads", "documents":"Documents", "desktop":"Desktop", "pictures":"Pictures",
                         "movies":"Movies", "music":"Music", "applications":"Applications", "home":""]
            guard let folder = names[value.lowercased()] else { throw NovaError("Unknown folder.") }
            let url = folder == "Applications" ? URL(fileURLWithPath: "/Applications") :
                FileManager.default.homeDirectoryForCurrentUser.appending(path: folder)
            guard workspace.open(url) else { throw NovaError("Couldn’t open that folder.") }
            target = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first.map { Target($0) }
            return Outcome(text: "Opened \(value.capitalized) in Finder.")
        case .site, .search:
            let url: URL
            if action.verb == .search {
                var parts = URLComponents(string: "https://www.google.com/search")!
                parts.queryItems = [URLQueryItem(name: "q", value: value)]
                guard let search = parts.url else { throw NovaError("Invalid search.") }
                url = search
            } else { url = try Self.site(value) }
            if let browser = Self.requestedBrowser(for: target?.openedApp) {
                let opened = try await workspace.open([url], withApplicationAt: browser, configuration: NSWorkspace.OpenConfiguration())
                target = Target(opened, openedApp: browser)
                track(opened)
            } else {
                guard workspace.open(url) else { throw NovaError("Couldn’t open the address.") }
                target = nil
            }
            return Outcome(text: action.verb == .search ? "Opened the web search." : "Opened \(url.host ?? value).")
        case .apps:
            let apps = workspace.runningApplications.filter { $0.activationPolicy == .regular }
                .compactMap(\.localizedName).sorted()
            return Outcome(text: "Open apps include " + apps.joined(separator: ", ") + ".", context: .info)
        case .time:
            return Outcome(text: Date.now.formatted(date: .complete, time: .shortened), context: .info)
        case .current:
            return Outcome(text: target?.name ?? "No other app is active.", context: .info)
        case .help:
            return Outcome(text: "I can open apps and folders, search the web, arrange windows, type, click named controls and explain selected text. Try “Open Calculator”, “Point to the search field” or “Draw a line from top left to bottom right”. Say “Stop listening” to turn off the mic.", context: .info)
        case .note:
            let dir = JournalStore().directory.appending(path: "Notes")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions:0o700])
            let url = dir.appending(path: "Note \(UUID().uuidString.prefix(8)).txt")
            try Data(value.utf8).write(to: url, options: .withoutOverwriting)
            let editor = try Self.installedApp("TextEdit")
            let app = try await workspace.open([url], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
            target = Target(app)
            return Outcome(text: "Created \(url.lastPathComponent) in Nova’s Notes folder.")
        case .clear:
            overlay.clear()
            return Outcome(text: "Cleared the overlay.", context: .mark)
        case .draw:
            if !overlay.drawing { overlay.togglePen() }
            return Outcome(text: "Drawing mode on. Press Esc to finish.", context: .mark)
        case .point, .box, .circle, .underline, .line, .arrow:
            try await mark(action, target: target, append: appendMark)
            return Outcome(text: "Marked \(value).", context: .mark)
        case .remember, .memory:
            throw NovaError("Memory is managed in chat.")
        default: break
        }
        guard let current = target else { throw NovaError("Switch to the app you want to control first.") }
        guard AX.trusted else { _ = try AX.root(current.pid); throw NovaError("Accessibility permission is required.") }
        try await activate(current)
        let root = try AX.root(current.pid)
        let height = NSScreen.screens.first?.frame.height ?? 0
        switch action.verb {
        case .window:
            try AX.arrange(root, mode: value, screens: NSScreen.screens.map { ($0.frame, $0.visibleFrame) }, height: height)
            return Outcome(text: "Requested \(value) for \(current.name).")
        case .read, .summarize:
            let text = try AX.selectedText(root)
            return action.verb == .read ? Outcome(text: text, context: .info) :
                Outcome(text: "Read the selection in \(current.name).", context: .info, selection: text)
        case .controls:
            let names = try await inspect(current, height: height).filter(\.pressable).map(\.name)
            let listed = names.prefix(22).joined(separator: ", ")
            return Outcome(text: listed.isEmpty ? "No labeled controls were exposed." : "In \(current.name) — \(listed).", context: .info)
        case .click:
            let items = try await inspect(current, height: height)
            guard let item = try AX.match(value, in: items, click: true) else {
                throw NovaError("No unique button labeled “\(value)” in \(current.name).")
            }
            try checkFront(current)
            try AX.click(item)
            return Outcome(text: "Pressed “\(item.name)” in \(current.name).")
        case .type, .key:
            if current.id?.lowercased().matches(#"terminal|iterm|scripteditor|passwords|keychainaccess|ghostty|warp-terminal"#) == true {
                throw NovaError("Keyboard control is unavailable in shell and credential apps.")
            }
            if action.verb == .type {
                try AX.type(value, into: root)
                return Outcome(text: "Inserted text into \(current.name).")
            }
            if let focus = AX.element(root, kAXFocusedUIElementAttribute), AX.secure(focus) {
                throw NovaError("Keyboard control is disabled in secure fields.")
            }
            try key(value, to: current)
            return Outcome(text: "Sent \(value) to \(current.name).")
        case .scroll:
            let vertical: Int32 = value == "up" ? 6 : value == "down" ? -6 : 0
            let horizontal: Int32 = value == "left" ? 6 : value == "right" ? -6 : 0
            guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
                                      wheel1: vertical, wheel2: horizontal, wheel3: 0) else { throw NovaError("Couldn’t scroll.") }
            if let win = try? AX.window(root), let frame = AX.frame(win, height: height) {
                event.location = frame.flipped(primaryHeight: height).centerPoint
            }
            event.postToPid(current.pid)
            return Outcome(text: "Sent scroll \(value) to \(current.name).")
        default:
            throw NovaError("Unknown command.")
        }
    }

    private func key(_ name: String, to target: Target) throws {
        let shortcuts: [String:(CGKeyCode, CGEventFlags)] = [
            "tab":(48,[]), "escape":(53,[]), "space":(49,[]), "return":(36,[]), "enter":(36,[]),
            "left arrow":(123,[]), "right arrow":(124,[]), "up arrow":(126,[]), "down arrow":(125,[]),
            "new tab":(17,.maskCommand), "new window":(45,.maskCommand), "refresh":(15,.maskCommand),
            "go back":(33,.maskCommand), "go forward":(30,.maskCommand), "select all":(0,.maskCommand),
            "undo":(6,.maskCommand), "redo":(6,[.maskCommand,.maskShift]), "copy":(8,.maskCommand), "paste":(9,.maskCommand)
        ]
        guard let (code, flags) = shortcuts[name],
              let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) else {
            throw NovaError("Unknown keyboard shortcut.")
        }
        try checkFront(target)
        down.flags = flags
        up.flags = flags
        down.postToPid(target.pid)
        up.postToPid(target.pid)
    }

    private func inspect(_ target: Target, height: CGFloat) async throws -> [AccessibleItem] {
        let task = Task.detached(priority: .userInitiated) {
            try AX.items(in: AX.root(target.pid), height: height)
        }
        return try await withTaskCancellationHandler(operation: { try await task.value }, onCancel: { task.cancel() })
    }

    private func locate(_ name: String, target: Target?, screen: NSScreen, label: inout String?) async throws -> CGRect {
        if let rect = try Landmark.position(name, on: screen.frame, cursor: NSEvent.mouseLocation) { return rect }
        if let rect = ownTarget(name) { return rect }
        if let target {
            try await activate(target)
            if AX.trusted {
                let height = NSScreen.screens.first?.frame.height ?? 0
                let items = try await inspect(target, height: height)
                try checkFront(target)
                if let match = try AX.match(name, in: items, click: false) {
                    if match.pressable { label = match.name }
                    return match.frame
                }
            }
        }
        if visualSearch { return try await ScreenText.find(name, screen: screen) }
        if !AX.trusted { throw NovaError("Allow Accessibility in Settings to locate app controls. You can still mark screen positions.") }
        throw NovaError("I couldn’t find “\(name)”. Try its exact label or enable visual search in Settings.")
    }

    private func mark(_ action: Action, target: Target?, append: Bool) async throws {
        guard let display = Overlay.display else { throw NovaError("No display is connected.") }
        let names = action.value.components(separatedBy: " → ")
        var label: String?
        let first = try await locate(names[0], target: target, screen: display, label: &label)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(first.centerPoint) }) ?? display
        let marks: [Mark]
        switch action.verb {
        case .line, .arrow:
            guard names.count == 2 else { throw NovaError("Choose two endpoints.") }
            let second = try await locate(names[1], target: target, screen: display, label: &label)
            marks = [.path([first.centerPoint, second.centerPoint], arrow: action.verb == .arrow)]
        case .circle:
            marks = [.outline(first.insetBy(dx: -9, dy: -7), circle: true)]
        case .box:
            marks = [.outline(first.insetBy(dx: -5, dy: -5), circle: false)]
        case .underline: marks = [.underline(first)]
        default: marks = Mark.pointer(first, screen: screen.frame)
        }
        try Task.checkCancellation()
        overlay.annotate(marks, append: append)
        if let label, let target, names.count == 1 {
            lastPoint = PointedControl(target: target, label: label, revision: overlay.revision)
        }
    }
}
