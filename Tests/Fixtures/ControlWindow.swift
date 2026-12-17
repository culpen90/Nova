import AppKit

/// Observe native hover delivery at the receiver's window, without a global
/// monitor. Only moves over the fixture's own button create a receipt. The
/// system pointer can stay anywhere outside this window throughout the test.
@MainActor
final class HoverWindow: NSWindow {
    /// Record the AppKit location the window actually received after crossing
    /// processes. As with ScrollProbe, a missing receipt fails the bounded wait
    /// in ControlTests instead of generating more input or requesting access.
    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard contentView?.hitTest(event.locationInWindow) is NSButton else { return }
        let point = convertPoint(toScreen: event.locationInWindow)
        let output = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathExtension("hover")
        try? "\(point.x) \(point.y)".write(to: output, atomically: true, encoding: .utf8)
    }
}

/// A separate destination to the right of Blueberry, away from the window
/// center. Only actual AppKit delivery to this view can produce the receipt.
/// This catches events that merely carry the right global point in the sender
/// but never reach the intended window. No global input monitor is installed.
@MainActor
final class ScrollProbe: NSScrollView {
    /// Let AppKit scroll a real document, then save the received tip in global
    /// points, signed vertical delta and resulting change in content offset.
    /// Allow a short animation interval before measuring. An unwritable file or
    /// missing event fails the parent's bounded wait without retrying input.
    override func scrollWheel(with event: NSEvent) {
        guard let window else { return }
        let point = window.convertPoint(toScreen: event.locationInWindow)
        let before = contentView.bounds.origin.y
        super.scrollWheel(with: event)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [self] in
            let receipt = "\(point.x) \(point.y) \(event.scrollingDeltaY) \(contentView.bounds.origin.y - before)"
            let output = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathExtension("wheel")
            try? receipt.write(to: output, atomically: true, encoding: .utf8)
        }
    }
}

/// A disposable target for Nova's Accessibility integration test.
@main @MainActor
final class Fixture: NSObject, NSApplicationDelegate {
    /// A normal titled window lets the routing test catch both screen-origin
    /// and title-bar offsets when converting to the destination's coordinates.
    let window = HoverWindow(contentRect: NSRect(x: 150, y: 150, width: 340, height: 180),
                             styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    let field = NSTextField(string: "Milk")
    let secure = NSSecureTextField(string: "")
    let output = URL(fileURLWithPath: CommandLine.arguments[1])

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let fixture = Fixture()
        app.delegate = fixture
        withExtendedLifetime(fixture) { app.run() }
    }

    /// Place the wheel probe in unused space without disturbing the initial
    /// selection or the press callback that switches focus to a password field.
    /// Signal readiness only after showing the window. The parent terminates
    /// the process on completion, with a 20-second fallback if the test exits.
    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "Nova control test"
        // Keep the test on the display used for typed relative coordinates.
        // Accept mouse movement explicitly because macOS can suppress it for
        // windows that have no need to respond to hovering.
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) {
            window.setFrameOrigin(CGPoint(x: screen.visibleFrame.minX + 100, y: screen.visibleFrame.minY + 100))
        }
        window.acceptsMouseMovedEvents = true
        let button = NSButton(title: "Blueberry", target: self, action: #selector(onClick))
        button.frame = CGRect(x: 20, y: 20, width: 120, height: 35)
        window.contentView?.addSubview(button)
        // Start midway through a tall unflipped document. Downward scrolling
        // must decrease the clip view's y origin and cannot hit an end stop.
        let probe = ScrollProbe(frame: CGRect(x: 150, y: 5, width: 180, height: 65))
        probe.hasVerticalScroller = true
        probe.drawsBackground = false
        probe.documentView = NSView(frame: CGRect(x: 0, y: 0, width: 145, height: 900))
        window.contentView?.addSubview(probe)
        probe.contentView.scroll(to: CGPoint(x: 0, y: 400))
        field.frame = CGRect(x: 20, y: 80, width: 230, height: 28)
        window.contentView?.addSubview(field)
        secure.frame = CGRect(x: 20, y: 120, width: 230, height: 28)
        window.contentView?.addSubview(secure)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeFirstResponder(field)
        field.selectText(nil)
        DispatchQueue.main.async { [self] in
            try? "ready".write(to: output.appendingPathExtension("ready"), atomically: true, encoding: .utf8)
        }
        Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { _ in exit(0) }
    }

    @objc func onClick() {
        window.makeFirstResponder(secure)
        try? field.stringValue.write(to: output, atomically: true, encoding: .utf8)
    }
}
