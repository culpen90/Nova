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

    func testBrowserPlanWaitsForApproval() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let agent = Agent(store: JournalStore(directory: dir), defaults: UserDefaults(suiteName: UUID().uuidString)!)
        defer { agent.stopAll() }
        let input = "open up chrome then go to github"
        for voice in [false, true] {
            if voice { agent.voice.onText?("Hey Nova, " + input) }
            else { agent.submit(input) }
            for _ in 0..<100 where agent.busy { try await Task.sleep(for: .milliseconds(10)) }
            let review = try XCTUnwrap(agent.review)
            XCTAssertFalse(review.proposed)
            XCTAssertEqual(review.request.voice, voice)
            XCTAssertEqual(review.actions, [.init(.app, "chrome"), .init(.site, "github.com")])
            XCTAssertEqual(agent.journal.turns.last?.kind, voice ? .voice : .text)
            agent.decline()
            XCTAssertNil(agent.review)
            XCTAssertEqual(agent.journal.turns.last?.text, "Canceled.")
        }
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
            _ = try await desktop.run(Action(.point, "Blueberry"), target: &target, appendMark: false)
            XCTAssertEqual(desktop.overlay.marks.count, 2)
            XCTAssertThrowsError(try desktop.followUp(Action(.click, "it"), target: nil))
            let follow = try desktop.followUp(Action(.click, "it"), target: target)
            XCTAssertTrue(follow.review)
            XCTAssertEqual(follow.label, "Click “Blueberry”")
            _ = try await desktop.run(follow, target: &target, appendMark: false)
            desktop.overlay.clear()
            XCTAssertThrowsError(try desktop.followUp(Action(.click, "it"), target: target))
            for _ in 0..<30 {
                if FileManager.default.fileExists(atPath: output.path) { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), "Chai")
            XCTAssertThrowsError(try AX.type("denied", into: app))
            let screens = NSScreen.screens.map { ($0.frame, $0.visibleFrame) }
            try AX.arrange(app, mode: "center", screens: screens, height: h)
            let frame = try XCTUnwrap(AX.frame(try AX.window(app), height: h))
            XCTAssertTrue(screens.contains { abs($0.1.midX - frame.midX) < 5 })
        } catch { XCTFail(error.localizedDescription) }
    }
}
