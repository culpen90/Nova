import XCTest
import AppKit
@testable import Nova
@testable import NovaCore

@MainActor
final class ControlTests: XCTestCase {
    func testBrowserSelectionIsExplicit() throws {
        XCTAssertNil(Desktop.requestedBrowser(for: nil))
        XCTAssertNil(Desktop.requestedBrowser(for: try Desktop.installedApp("Calculator")))
        let safari = try Desktop.installedApp("Safari")
        XCTAssertEqual(Desktop.requestedBrowser(for: safari), safari)
        if NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") != nil {
            let chrome = try Desktop.installedApp("chrome")
            XCTAssertEqual(Desktop.requestedBrowser(for: chrome), chrome)
        }
    }

    /// A single model response can request both app and URL. Replay that batch
    /// for keyboard and microphone paths and cancel each review. Neither step
    /// may reach a browser during this offline regression test.
    func testBrowserPlanWaitsForApproval() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let batch = ModelFixture.Reply.tools(("open_app", ["app": "chrome"]), ("open_website", ["url": "github.com"]))
        let agent = Agent(store: JournalStore(directory: dir), defaults: UserDefaults(suiteName: UUID().uuidString)!,
                          qwen: ModelFixture([batch, batch]).client)
        defer { agent.stopAll() }
        let input = "open up chrome then go to github"
        for voice in [false, true] {
            if voice { agent.voice.onText?("Hey Nova, " + input) }
            else { agent.submit(input) }
            for _ in 0..<100 where agent.busy { try await Task.sleep(for: .milliseconds(10)) }
            let review = try XCTUnwrap(agent.review)
            XCTAssertEqual(review.request.input, voice ? "Hey Nova, " + input : input)
            XCTAssertEqual(review.request.voice, voice)
            XCTAssertEqual(review.actions, [.init(.app, "chrome"), .init(.site, "github.com")])
            XCTAssertEqual(agent.journal.turns.last?.kind, voice ? .voice : .text)
            agent.decline()
            XCTAssertNil(agent.review)
            XCTAssertEqual(agent.journal.turns.last?.text, "Canceled.")
        }
    }

    /// Check a real installed bundle without opening or activating anything.
    /// Compare only Finder's status with the OS, never enumerate personal apps.
    /// The model receives a boolean while the receipt remains readable. A
    /// nonexistent bundle must fail instead of reporting that it is closed.
    func testRunningToolIsReadOnly() async throws {
        try XCTSkipUnless(DesktopSession.unlocked, "Requires an unlocked desktop for the native check")
        let desktop = Desktop()
        var target: Target?
        let expected = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder")
            .contains { !$0.isTerminated }
        let outcome = try await desktop.run(.init(.running, "Finder"), target: &target, appendMark: false)
        let data = Data(try XCTUnwrap(outcome.result).utf8)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["app"] as? String, "Finder")
        XCTAssertEqual(json["running"] as? Bool, expected)
        XCTAssertNil(target)
        do {
            _ = try await desktop.run(.init(.running, UUID().uuidString), target: &target, appendMark: false)
            XCTFail("A missing app must not be reported as closed")
        } catch is NovaError { XCTAssertNil(target) }
    }

    func testNameAmbiguity() throws {
        let mock = AXUIElementCreateApplication(getpid())
        let first = AccessibleItem(element: mock, name: "Search", frame: CGRect(x: 0,y: 0,width: 25,height: 20), pressable: true)
        let second = AccessibleItem(element: mock, name: "Search", frame: CGRect(x: 110,y: 0,width: 25,height: 20), pressable: true)
        let third = AccessibleItem(element: mock, name: "Search Help", frame: .zero, pressable: false)
        XCTAssertThrowsError(try AX.match("search", in: [first,second], click: true))
        XCTAssertThrowsError(try AX.match("search", in: [first,second], click: false))
        let plus = AccessibleItem(element: mock, name: "+", frame: .zero, pressable: true)
        XCTAssertEqual(try AX.match("+", in: [plus], click: true)?.name, "+")
        XCTAssertNil(try AX.match("Search!", in: [first], click: true))
        XCTAssertNil(try AX.match("sear", in: [first], click: true))
        XCTAssertNil(try AX.match("Search Help", in: [third], click: true))
        XCTAssertEqual(try AX.match("Search", in: [third,first], click: false)?.name, "Search")
    }

    func testSessionPolicy() {
        XCTAssertFalse(DesktopSession.available(console: true, loggedIn: true, locked: true))
        XCTAssertFalse(DesktopSession.available(console: false, loggedIn: true, locked: nil))
        XCTAssertFalse(DesktopSession.available(console: true, loggedIn: false, locked: nil))
        XCTAssertTrue(DesktopSession.available(console: true, loggedIn: true, locked: nil))
        XCTAssertTrue(DesktopSession.available(console: true, loggedIn: true, locked: false))
        if !DesktopSession.unlocked { XCTAssertThrowsError(try DesktopSession.requireUnlocked()) }
    }

    /// Require an unlocked, trusted test host and compile a short-lived standalone
    /// target so real AX hit testing, hover, wheel routing and button dispatch cross a
    /// process boundary. Use only the fixture's window and files. The test never
    /// grants permissions or posts a global click. Keep the physical mouse still
    /// during this check so unexpected movement by Nova would be observable.
    func testControlWindow() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["NOVA_LIVE"] == "1", "Run NOVA_LIVE=1 to test the temporary control window")
        try XCTSkipUnless(DesktopSession.unlocked, "The Mac is locked. Window control requires an unlocked session.")
        try XCTSkipUnless(AX.trusted, "Accessibility is unavailable to the test runner")
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let binary = dir.appending(path: "ControlWindow")
        let output = dir.appending(path: "tap.txt")
        let build = Process()
        build.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        build.arguments = ["swiftc", "-parse-as-library", root.appending(path: "Fixtures/ControlWindow.swift").path, "-o", binary.path]
        try build.run()
        build.waitUntilExit()
        XCTAssertEqual(build.terminationStatus, 0)
        let process = Process()
        process.executableURL = binary
        process.arguments = [output.path]
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        _ = NSApplication.shared
        let h = try XCTUnwrap(NSScreen.screens.first).frame.height
        for _ in 0..<60 {
            if FileManager.default.fileExists(atPath: output.appendingPathExtension("ready").path) { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let app = try AX.root(process.processIdentifier)
        for _ in 0..<60 {
            if AX.element(app, kAXFocusedWindowAttribute) != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard AX.element(app, kAXFocusedWindowAttribute) != nil else {
            XCTFail("Fixture has no focused window")
            return
        }
        // A failure now identifies which cross-process step failed, especially
        // when two commands could both report the same hit-testing error.
        var stage = "Inspecting the fixture"
        do {
            let items = try AX.items(in: app, height: h, includeMenu: false)
            let blueberry = try XCTUnwrap(AX.match("Blueberry", in: items, click: true))
            XCTAssertEqual(try AX.selectedText(app), "Milk")
            try AX.type("Chai", into: app)
            XCTAssertEqual(blueberry.name, "Blueberry")
            let desktop = Desktop()
            defer { desktop.overlay.clear() }
            let fixture = try XCTUnwrap(NSRunningApplication(processIdentifier: process.processIdentifier))
            var target: Target? = Target(fixture)
            let mouse = NSEvent.mouseLocation
            // Aim off center. Only the designated subview records delivery.
            // Convert from the real button frame, so moving the fixture or
            // running on a scaled display does not assume a fixed window origin.
            let tip = blueberry.frame.centerPoint
            let point = CGPoint(x: (tip.x + 170).rounded(), y: tip.y.rounded())
            let display = try XCTUnwrap(Overlay.display).frame
            let name = "\(Int(point.x - display.minX)), \(Int(display.maxY - point.y))"
            stage = "Scrolling the off-center view"
            _ = try await desktop.run(Action(.moveCursor, name), target: &target, appendMark: false)
            XCTAssertEqual(desktop.overlay.cursorPosition, point)
            XCTAssertThrowsError(try desktop.followUp(Action(.click, "there"), target: target))
            // Neither a literal point on another view nor a mismatched PID
            // can pass the live hit test, even with an otherwise valid button.
            XCTAssertThrowsError(try AX.verifyHit(at: point, height: h, pid: process.processIdentifier, expected: blueberry.element))
            XCTAssertThrowsError(try AX.verifyHit(at: tip, height: h, pid: getpid(), expected: blueberry.element))
            _ = try await desktop.run(Action(.scroll, "down"), target: &target, appendMark: false)
            let wheel = output.appendingPathExtension("wheel")
            for _ in 0..<30 {
                if FileManager.default.fileExists(atPath: wheel.path) { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            let receipt = try String(contentsOf: wheel, encoding: .utf8).split(separator: " ").compactMap { Double($0) }
            XCTAssertEqual(receipt.count, 4)
            if receipt.count == 4 {
                XCTAssertEqual(receipt[0], point.x, accuracy: 1)
                XCTAssertEqual(receipt[1], point.y, accuracy: 1)
                XCTAssertLessThan(receipt[2], 0)
                XCTAssertLessThan(receipt[3], 0, "The document itself should scroll down")
            }
            // A hover sends a mouse move to the fixture without pressing its
            // button. An ordinary point never needs a native mouse event.
            let hover = output.appendingPathExtension("hover")
            stage = "Hovering over Blueberry"
            _ = try await desktop.run(.init(.hover, "Blueberry"), target: &target, appendMark: false)
            for _ in 0..<30 {
                if FileManager.default.fileExists(atPath: hover.path) { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            let location = try String(contentsOf: hover, encoding: .utf8).split(separator: " ").compactMap { Double($0) }
            XCTAssertEqual(location.count, 2)
            if location.count == 2 {
                XCTAssertEqual(location[0], tip.x, accuracy: 1)
                XCTAssertEqual(location[1], tip.y, accuracy: 1)
            }
            stage = "Rejecting a dismissed cursor"
            let stale = try desktop.followUp(.init(.click, "there"), target: target)
            desktop.overlay.hideCursor()
            do {
                _ = try await desktop.run(stale, target: &target, appendMark: false)
                XCTFail("Hiding the pointer during approval must invalidate the click")
            } catch is NovaError {}
            XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
            // Bind a real move-then-click request and move the test window out
            // from under the tip between steps. Even the same AX element must
            // be rejected at a new location. Restore the window for the press.
            stage = "Rejecting a moved button"
            let plan = try desktop.resolveReferences([.init(.moveCursor, "Blueberry"), .init(.click, "there")], target: target)
            _ = try await desktop.run(plan[0], target: &target, appendMark: false)
            let activeWindow = try AX.window(app)
            let saved = try XCTUnwrap(AX.frame(activeWindow, height: h)).flipped(primaryHeight: h).origin
            /// AX can acknowledge a window move before WindowServer updates the
            /// topmost hit. Require both frame and button hit to settle within
            /// one second in the test setup. Production never retries a click.
            func positionFixture(offset: CGFloat) async throws {
                var origin = CGPoint(x: saved.x, y: saved.y - offset)
                let expected = CGPoint(x: tip.x, y: tip.y + offset)
                try AX.set(activeWindow, kAXPositionAttribute, XCTUnwrap(AXValueCreate(.cgPoint, &origin)))
                for _ in 0..<40 {
                    try await Task.sleep(for: .milliseconds(25))
                    if AX.frame(blueberry.element, height: h)?.centerPoint == expected,
                       (try? AX.verifyHit(at: expected, height: h, pid: process.processIdentifier, expected: blueberry.element)) != nil {
                        return
                    }
                }
                throw NovaError("The test window did not settle at the requested offset.")
            }
            try await positionFixture(offset: 70)
            do {
                _ = try await desktop.run(plan[1], target: &target, appendMark: false)
                XCTFail("A moved control must not inherit the old press")
            } catch is NovaError {}
            XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
            stage = "Pressing the restored button"
            try await positionFixture(offset: 0)
            // The indicator cannot intercept its own hit test. The same visible
            // tip must survive review, then reach exactly the named AX button.
            _ = try await desktop.run(Action(.point, "Blueberry"), target: &target, appendMark: false)
            XCTAssertEqual(desktop.overlay.cursorPosition, tip)
            XCTAssertEqual(desktop.overlay.marks.count, 2)
            XCTAssertThrowsError(try desktop.followUp(Action(.click, "it"), target: nil))
            let follow = try desktop.followUp(Action(.click, "it"), target: target)
            XCTAssertTrue(follow.review)
            XCTAssertEqual(follow.label, "Click “Blueberry”")
            _ = try await desktop.run(follow, target: &target, appendMark: false)
            XCTAssertEqual(desktop.overlay.cursorPosition, tip)
            XCTAssertEqual(NSEvent.mouseLocation, mouse, "Nova must leave the hardware pointer alone")
            desktop.overlay.clear()
            XCTAssertThrowsError(try desktop.followUp(Action(.click, "it"), target: target))
            for _ in 0..<30 {
                if FileManager.default.fileExists(atPath: output.path) { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), "Chai")
            XCTAssertThrowsError(try AX.type("denied", into: app))
            stage = "Centering the fixture"
            let screens = NSScreen.screens.map { ($0.frame, $0.visibleFrame) }
            try AX.arrange(app, mode: "center", screens: screens, height: h)
            let frame = try XCTUnwrap(AX.frame(try AX.window(app), height: h))
            XCTAssertTrue(screens.contains { abs($0.1.midX - frame.midX) < 5 })
        } catch { XCTFail("\(stage) failed. \(error.localizedDescription)") }
    }
}
