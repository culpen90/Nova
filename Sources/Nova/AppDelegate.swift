import AppKit
import SwiftUI
import NovaCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private var agent: Agent!
    private var statusItem: NSStatusItem!
    private var window: NSWindow!
    private let shortcuts = Shortcuts()

    func applicationDidFinishLaunching(_ notification: Notification) {
        agent = Agent()
        agent.bringForward = { [weak self] in self?.show() }
        agent.statusChanged = { [weak self] in self?.refreshIcon() }
        mainMenu()
        let root = NSHostingController(rootView: ChatView(agent: agent))
        window = NSWindow(contentViewController: root)
        window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        window.title = "Nova"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        window.setContentSize(NSSize(width: 553, height: 638))
        window.contentMinSize = NSSize(width: 460, height: 570)
        window.center()
        window.setFrameAutosaveName("Nova.MainWindow")
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        refreshIcon()
        shortcuts.action = { [weak self] key in
            guard let self else { return }
            switch key {
            case 0: self.show()
            case 1: self.toggleVoice()
            case 2: self.toggleDraw()
            case 3: self.stop()
            case 4: self.clearOverlay()
            default: break
            }
        }
        if !shortcuts.register() { agent.problem = "A global shortcut is in use. All commands are available from Nova’s menu bar icon." }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification] {
            center.addObserver(self, selector: #selector(pause(_:)), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(pause(_:)), name: .init("com.apple.screenIsLocked"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(displayChanged(_:)),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        show()
        Task { await agent.checkModel(startIfNeeded: true) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) {
        shortcuts.unregister()
        agent.stopAll()
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if let warning = agent.warning { agent.dismissWarning(warning.id) }
        if agent.review != nil { agent.decline() }
        sender.orderOut(nil)
        return false
    }
    @objc func show() {
        guard let window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApplication.shared.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
    @objc func pause(_ notification: Notification) { stop() }
    @objc func displayChanged(_ notification: Notification) { clearOverlay() }
    @objc func toggleVoice() { agent.voice.toggle() }
    @objc func toggleDraw() { agent.desktop.overlay.togglePen() }
    @objc func stop() { agent.stopAll() }
    @objc func clearOverlay() { agent.desktop.overlay.clear() }
    @objc func preferences() { show(); if agent.warning == nil { agent.settings = true } }
    @objc func disableAlwaysAllow() { agent.disableAlwaysAllow() }
    @objc func examples() { show(); agent.submit("What can you do?") }

    func refreshIcon() {
        guard let button = statusItem?.button else { return }
        let icon: String = if agent.voice.active { "mic.fill" }
            else if agent.alwaysAllow { "exclamationmark.shield.fill" }
            else if agent.drawing { "pencil.tip" } else { "waveform" }
        button.image = NSImage(systemSymbolName: icon, accessibilityDescription: "Nova")
        button.contentTintColor = agent.alwaysAllow ? .systemRed : nil
        button.title = agent.voice.active ? " " + agent.voice.phase.rawValue : agent.busy ? " …" : ""
        button.toolTip = "Nova · " + agent.voice.phase.rawValue + (agent.alwaysAllow ? " · Always Allow is on" : "")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: "Show Nova     ⌃⌥N", action: #selector(show), keyEquivalent: "").target = self
        menu.addItem(withTitle: agent.voice.active ? "Stop Voice     ⌃⌥Space" : "Start Voice     ⌃⌥Space",
                     action: #selector(toggleVoice), keyEquivalent: "").target = self
        menu.addItem(withTitle: agent.drawing ? "Finish Drawing     ⌃⌥D" : "Draw on Screen     ⌃⌥D",
                     action: #selector(toggleDraw), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Clear Overlay     ⌃⌥K", action: #selector(clearOverlay), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Stop Everything     ⌃⌥.", action: #selector(stop), keyEquivalent: "").target = self
        menu.addItem(.separator())
        if agent.alwaysAllow {
            menu.addItem(withTitle: "Turn Off Always Allow", action: #selector(disableAlwaysAllow), keyEquivalent: "").target = self
        }
        menu.addItem(withTitle: "Settings…", action: #selector(preferences), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Quit Nova", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    private func mainMenu() {
        let bar = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let menu = NSMenu(title: title)
            let parent = bar.addItem(withTitle: title, action: nil, keyEquivalent: "")
            parent.submenu = menu
            return menu
        }
        let app = submenu("Nova")
        app.addItem(withTitle: "About Nova", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(withTitle: "Settings…", action: #selector(preferences), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Nova", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit Nova", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = submenu("Edit")
        for (name, selector, key) in [("Undo","undo:","z"),("Redo","redo:","Z"),("Cut","cut:","x"),("Copy","copy:","c"),
                                       ("Paste","paste:","v"),("Select All","selectAll:","a")] {
            edit.addItem(withTitle: name, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        let window = submenu("Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let help = submenu("Help")
        help.addItem(withTitle: "What can Nova do?", action: #selector(examples), keyEquivalent: "").target = self
        NSApp.mainMenu = bar
    }
}
