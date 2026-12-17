import AppKit

/// A disposable target for Nova's Accessibility integration test.
@main @MainActor
final class Fixture: NSObject, NSApplicationDelegate {
    let window = NSWindow(contentRect: NSRect(x: 150, y: 150, width: 340, height: 180),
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

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "Nova control test"
        let button = NSButton(title: "Blueberry", target: self, action: #selector(onClick))
        button.frame = CGRect(x: 20, y: 20, width: 120, height: 35)
        window.contentView?.addSubview(button)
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
