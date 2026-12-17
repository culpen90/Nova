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
    /// Track the source of the last actionable mark. A replacement button
    /// with the same title cannot inherit a press. A bare position in the
    /// current app can support a scroll but can never supply a button.
    private struct PointedControl {
        /// Both the process and bundle must still match the request's app.
        let target: Target
        /// Present only for an AX result. Presses additionally require AXPress.
        let item: AccessibleItem?
        /// A static circle or box can resolve "it", but "click there" and
        /// scrolling must follow the actual pointer rather than a drawing.
        let atCursor: Bool
        /// Clearing, expiring or replacing the overlay invalidates this reference.
        let revision: UUID
    }
    /// Last target available for a follow-up. Always compare the revision
    /// before reading it, including when approval has been pending for a while.
    private var lastPoint: PointedControl?

    /// Validate the current overlay identity and destination app together.
    /// A clear, timeout, new mark or cross-app request makes the old binding
    /// unusable even if the new control happens to have the same name.
    private func reference(in target: Target?) -> PointedControl? {
        guard let target, let lastPoint, lastPoint.revision == overlay.revision,
              lastPoint.target.pid == target.pid, lastPoint.target.id == target.id else { return nil }
        return lastPoint
    }

    /// "Click there" specifically means the visible cursor. A static box left
    /// somewhere else can still answer "click that" but cannot redirect a
    /// cursor-specific press. The user's mouse never supplies a click target.
    private func refersToCursor(_ action: Action) -> Bool {
        action.verb == .click && action.value.matches(#"^(?:there|(?:at |with )?(?:your|nova['’]s) (?:cursor|pointer|mouse))$"#)
    }

    /// Interpret only a whole conversational reference, never part of a label.
    /// A bare "click" still carries no target, even with Always Allow enabled.
    private func isReference(_ action: Action) -> Bool {
        refersToCursor(action) || ([.point, .moveCursor, .click, .box, .circle, .underline].contains(action.verb)
            && ["it","that","this","that one","this one"].contains(action.value.lowercased()))
    }

    /// Resolve a reference before presenting the review so the user sees an
    /// actual label. OCR and coordinates never qualify. Keep the special press
    /// verb so execution can reject references that expire during review.
    func followUp(_ action: Action, target: Target?) throws -> Action {
        guard isReference(action) else { return action }
        guard let point = reference(in: target), let item = point.item, item.pressable,
              !refersToCursor(action) || point.atCursor else {
            throw NovaError("Please name the control, or point to it in the same app first.")
        }
        return Action(action.verb == .click ? .pointedClick : action.verb, item.name)
    }

    /// Resolve before executing *any* step. In "move your cursor to Save then
    /// click there" the preceding explicit label is all we can show for review.
    /// Execution additionally requires that exact AX match from the move. Never
    /// borrow an older mark across an intervening app change or plan step.
    func resolveReferences(_ actions: [Action], target: Target?) throws -> [Action] {
        var result = [Action]()
        for action in actions {
            if result.isEmpty {
                result.append(try followUp(action, target: target))
            } else if isReference(action) {
                guard action.verb == .click, let move = result.last,
                      [.moveCursor, .point, .hover].contains(move.verb), !move.value.isEmpty else {
                    throw NovaError("Name the button or move Nova’s cursor to it immediately before clicking.")
                }
                result.append(Action(.pointedClick, move.value))
            } else {
                result.append(action)
            }
        }
        return result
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

    /// A PID alone can be recycled. Require the expected bundle as well as
    /// frontmost status, an unlocked desktop and an uncanceled task after waits.
    private func checkFront(_ target: Target) throws {
        try DesktopSession.requireUnlocked()
        try Task.checkCancellation()
        guard let active = workspace.frontmostApplication,
              active.processIdentifier == target.pid, active.bundleIdentifier == target.id else {
            throw NovaError("Focus changed. Switch back to \(target.name) and try again.")
        }
    }

    /// A model suggestion only guides the cursor. Refresh its AX frame after
    /// model latency, then bind the visible reference to the original element.
    /// A later press goes through separate review and live hit testing.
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
              let screen = NSScreen.screens.first(where: { $0.frame.containsHotspot(frame.centerPoint) }) else {
            throw NovaError("The control moved out of view. Please try again.")
        }
        try await overlay.moveCursor(to: frame.centerPoint)
        try checkFront(target)
        overlay.annotate(Mark.pointer(frame, screen: screen.frame), append: false)
        rememberCursor(in: target, item: AccessibleItem(element: candidate.element, name: candidate.name,
                                                        frame: frame, pressable: true))
        return Outcome(text: "Try “\(label)” in \(target.name).", context: .info)
    }

    /// Run a previously routed step. Pure cursor destinations share the pointing
    /// path and can work with no app. Presses, hovering and scrolling pass the
    /// target, Accessibility and activation guards below, including in automatic
    /// mode. Recheck focus after every suspension before dispatching input.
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
            return Outcome(text: "I can open apps and folders, search the web, arrange windows, type, click named controls and explain selected text. Try “Move your cursor to the top right” or “Point to the search field”. My cursor leaves yours free. Say “Hide your cursor” to dismiss it or “Stop listening” to turn off the mic.", context: .info)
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
        case .hideCursor:
            overlay.hideCursor()
            return Outcome(text: "Hid Nova’s cursor.", context: .mark)
        case .moveCursor:
            // Showing an already visible pointer must not erase its binding.
            if !value.isEmpty || overlay.cursorPosition == nil {
                try await mark(action, target: target, append: appendMark)
            }
            return Outcome(text: value.isEmpty ? "Showing Nova’s cursor." : "Moved Nova’s cursor to \(value).", context: .mark)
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
        if action.verb == .pointedClick && reference(in: current)?.item?.pressable != true {
            throw NovaError("Point to a named button in the same app first. Screen positions can’t be clicked.")
        }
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
        case .click, .pointedClick, .hover:
            return try await useButton(action, in: current, height: height)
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
            return try await scroll(action, in: current, root: root, height: height)
        default:
            throw NovaError("Unknown command.")
        }
    }

    /// Remember the app that can reuse this *completed* position for scrolling.
    /// The independent click reference has a stronger requirement. A specific,
    /// pressable AX element must have supplied the destination. Passing nil for
    /// an explicit screen position permits scrolling only, never a blind click.
    private func rememberCursor(in target: Target, item: AccessibleItem? = nil) {
        lastPoint = PointedControl(target: target, item: item, atCursor: true, revision: overlay.revision)
    }

    /// Move to one exact, unambiguous AX button, then use the tip to verify it
    /// again before AXPress or native hover. A second scan is intentional. Even
    /// a short animation lets a button move, change its title or gain a duplicate.
    /// Reusing a reviewed reference also requires the original element identity.
    /// Failed validation sends no input and never falls back to the user's mouse.
    private func useButton(_ action: Action, in target: Target, height: CGFloat) async throws -> Outcome {
        let items = try await inspect(target, height: height)
        try checkFront(target)
        guard let item = try AX.match(action.value, in: items, click: true) else {
            throw NovaError("No unique button labeled “\(action.value)” in \(target.name).")
        }
        if action.verb == .pointedClick {
            guard let original = reference(in: target)?.item,
                  CFEqual(original.element, item.element), item.frame.containsHotspot(original.frame.centerPoint),
                  try AX.match(action.value, in: [original], click: true) != nil else {
                throw NovaError("That reference changed or expired. Point to the named button again.")
            }
        }
        try await overlay.moveCursor(to: item.frame.centerPoint)
        let refreshed = try await inspect(target, height: height)
        guard let tip = overlay.cursorPosition,
              let current = try AX.match(action.value, in: refreshed, click: true),
              CFEqual(item.element, current.element), current.frame.containsHotspot(tip),
              AX.read(current.element, kAXEnabledAttribute) as? Bool != false else {
            throw NovaError("The button moved, changed or is disabled. Check the target and try again.")
        }
        try AX.verifyHit(at: tip, height: height, pid: target.pid, expected: current.element)
        if action.verb == .hover {
            // Only an explicitly requested hover dispatches a mouse move. Send
            // one to the destination, never to the controls along the animation.
            let event = try CursorEvent.make(action, at: tip, height: height, pid: target.pid)
            try checkFront(target)
            event.postToPid(target.pid)
            rememberCursor(in: target, item: current)
            return Outcome(text: "Sent a hover over “\(current.name)” in \(target.name).")
        }
        try checkFront(target)
        try AX.click(current)
        rememberCursor(in: target)
        overlay.acknowledgeInput()
        return Outcome(text: "Pressed “\(current.name)” in \(target.name).")
    }

    /// Scroll at Nova's tip when it was placed in this app's focused window.
    /// Without a usable anchor, show the historical window-center destination
    /// explicitly. If we cannot verify a window, fail instead of silently letting
    /// a new CGEvent inherit the location of the physical mouse.
    private func scroll(_ action: Action, in target: Target, root: AXUIElement, height: CGFloat) async throws -> Outcome {
        let window = try AX.window(root)
        guard let frame = AX.frame(window, height: height) else { throw NovaError("I couldn’t locate the active window.") }
        let destination: CGPoint
        if reference(in: target)?.atCursor == true,
           let point = overlay.cursorPosition, frame.containsHotspot(point) {
            destination = point
        } else {
            destination = frame.centerPoint
        }
        try await overlay.moveCursor(to: destination)
        guard let tip = overlay.cursorPosition, CFEqual(try AX.window(root), window),
              AX.frame(window, height: height)?.containsHotspot(tip) == true else {
            throw NovaError("The active window changed. Check the target and try again.")
        }
        try AX.verifyHit(at: tip, height: height, pid: target.pid, expected: window)
        let event = try CursorEvent.make(action, at: tip, height: height, pid: target.pid)
        try checkFront(target)
        event.postToPid(target.pid)
        rememberCursor(in: target)
        overlay.acknowledgeInput()
        return Outcome(text: "Sent scroll \(action.value) to \(target.name).")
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

    /// Keep the source of a destination with its geometry. The frame alone is
    /// always safe for display. Only a deliberate landmark or AX control can
    /// anchor scrolling, and only a pressable AX item can authorize a follow-up.
    private struct Destination {
        /// Global AppKit points. The cursor tip and line endpoints use the center.
        let frame: CGRect
        /// Absent for geometry, our own anchors and visual search results.
        var item: AccessibleItem? = nil
        /// Opt in at the source rather than guessing from the absence of a name.
        var scrollable = false
    }

    /// Resolve in order of increasing access. "My cursor" samples the physical
    /// pointer once. "Your cursor" reads Nova's existing tip, without promoting
    /// an old visual-only result into a new input target. An empty destination is
    /// reserved for showing the cursor and must never trigger a visual search.
    private func locate(_ name: String, target: Target?, screen: NSScreen) async throws -> Destination {
        if name.isEmpty || name.matches(#"^(?:your|nova['’]s) (?:cursor|pointer|mouse)$"#) {
            guard let point = overlay.cursorPosition ?? (name.isEmpty ? screen.frame.centerPoint : nil) else {
                throw NovaError("Nova’s cursor is hidden. Say “Show your cursor” first.")
            }
            return Destination(frame: CGRect(x: point.x - 12, y: point.y - 12, width: 24, height: 24))
        }
        if let rect = try Landmark.position(name, on: screen.frame, cursor: NSEvent.mouseLocation) {
            return Destination(frame: rect, scrollable: true)
        }
        if let rect = ownTarget(name) { return Destination(frame: rect) }
        if let target {
            try await activate(target)
            if AX.trusted {
                let height = NSScreen.screens.first?.frame.height ?? 0
                let items = try await inspect(target, height: height)
                try checkFront(target)
                if let match = try AX.match(name, in: items, click: false) {
                    return Destination(frame: match.frame, item: match, scrollable: true)
                }
            }
        }
        if visualSearch { return Destination(frame: try await ScreenText.find(name, screen: screen)) }
        if !AX.trusted { throw NovaError("Allow Accessibility in Settings to locate app controls. You can still mark screen positions.") }
        throw NovaError("I couldn’t find “\(name)”. Try its exact label or enable visual search in Settings.")
    }

    /// Route explicit moves and ordinary pointing through the same locator.
    /// A move leaves ink untouched. Pointing keeps its outline and arrow. Other
    /// drawing commands stay static and cannot convert either line endpoint to a
    /// click. Publish references only after the final overlay revision is known.
    private func mark(_ action: Action, target: Target?, append: Bool) async throws {
        guard let display = Overlay.display else { throw NovaError("No display is connected.") }
        let line = action.verb == .line || action.verb == .arrow
        let names = line ? action.value.components(separatedBy: " → ") : [action.value]
        let destination = try await locate(names[0], target: target, screen: display)
        let first = destination.frame
        let screen = NSScreen.screens.first(where: { $0.frame.containsHotspot(first.centerPoint) }) ?? display
        let marks: [Mark]
        switch action.verb {
        case .line, .arrow:
            guard names.count == 2 else { throw NovaError("Choose two endpoints.") }
            let second = try await locate(names[1], target: target, screen: display)
            marks = [.path([first.centerPoint, second.frame.centerPoint], arrow: action.verb == .arrow)]
        case .circle:
            marks = [.outline(first.insetBy(dx: -9, dy: -7), circle: true)]
        case .box:
            marks = [.outline(first.insetBy(dx: -5, dy: -5), circle: false)]
        case .underline: marks = [.underline(first)]
        case .moveCursor: marks = []
        default: marks = Mark.pointer(first, screen: screen.frame)
        }
        try Task.checkCancellation()
        try DesktopSession.requireUnlocked()
        let moving = action.verb == .moveCursor || action.verb == .point
        if moving {
            try await overlay.moveCursor(to: first.centerPoint)
            if let target, destination.item != nil { try checkFront(target) }
        }
        if !marks.isEmpty { overlay.annotate(marks, append: append) }
        if let target, !line {
            if moving && destination.scrollable {
                rememberCursor(in: target, item: destination.item)
            } else if let item = destination.item, item.pressable {
                lastPoint = PointedControl(target: target, item: item, atCursor: false, revision: overlay.revision)
            }
        }
    }
}
