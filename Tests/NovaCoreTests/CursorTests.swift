import AppKit
import XCTest
@testable import Nova
@testable import NovaCore

/// Exercise real tool validation, approval routing and nonactivating pointer without
/// granting Accessibility, contacting a model or clicking another app. The live
/// process-to-process dispatch checks are in ControlTests.testControlWindow.
@MainActor
final class CursorTests: XCTestCase {
    /// Standalone cursor references must come from a verified prior step.
    /// The model cannot create an internal pointedClick or claim an expired
    /// reference. A destination by itself grants no permission to click.
    func testCursorToolsAndSafety() throws {
        let hover = Action(.hover, "Blueberry")
        XCTAssertTrue(hover.review)
        XCTAssertTrue(hover.targetsApp)
        XCTAssertFalse(hover.isMark)
        let call = try Qwen.Call(["function": ["name": "pointedClick", "arguments": ["button": "Blueberry"]] as [String: Any]])
        XCTAssertThrowsError(try Intent.action(for: call))
        let desktop = Desktop()
        for name in ["there", "at your cursor", "with Nova’s mouse", "it"] {
            XCTAssertThrowsError(try desktop.followUp(Action(.click, name), target: nil))
        }
        XCTAssertThrowsError(try desktop.resolveReferences([.init(.app, "Notes"), .init(.click, "there")], target: nil))
        for verb: Action.Verb in [.moveCursor, .hideCursor] {
            let action = Action(verb)
            XCTAssertEqual(action.review, verb == .moveCursor)
            XCTAssertFalse(action.targetsApp)
            XCTAssertTrue(action.isMark)
        }
    }

    /// Supply canned Ollama calls and replace dispatch in an isolated journal and preference suite.
    /// A review must name Blueberry before *either* step, and cancel must run
    /// neither. The voice path is fed text directly, without microphone access.
    /// Also exercise the native hover review and its opt-in automatic path
    /// without changing the user's real Always Allow preference.
    func testMoveAndPressWaitForOneNamedReview() async throws {
        let id = UUID().uuidString
        let dir = FileManager.default.temporaryDirectory.appending(path: id)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: id))
        var plans = [[Action]]()
        let move = ModelFixture.Reply.tools(("move_cursor", ["target": "Blueberry"]), ("click", ["button": "there"]))
        let model = ModelFixture([move, move, .tool("hover", ["button": "Blueberry"]), move])
        let agent = Agent(store: JournalStore(directory: dir), defaults: defaults, qwen: model.client) { plan, _ in
            plans.append(plan)
        }
        defer {
            agent.stopAll()
            defaults.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: dir)
        }
        let request = "Move your cursor to Blueberry then click there"
        for voice in [false, true] {
            if voice { agent.voice.onText?("Hey Nova, " + request) }
            else { agent.submit(request) }
            for _ in 0..<100 where agent.busy { try await Task.sleep(for: .milliseconds(10)) }
            let review = try XCTUnwrap(agent.review)
            XCTAssertEqual(review.actions, [.init(.moveCursor, "Blueberry"), .init(.pointedClick, "Blueberry")])
            XCTAssertTrue(review.actions[1].targetsApp)
            XCTAssertTrue(review.actions[1].review)
            XCTAssertEqual(review.actions.map(\.label), ["Move Nova’s cursor to “Blueberry”", "Click “Blueberry”"])
            XCTAssertTrue(plans.isEmpty)
            if voice { agent.confirm(review.id) } else { agent.decline() }
        }
        for _ in 0..<100 where agent.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(plans, [[.init(.moveCursor, "Blueberry"), .init(.pointedClick, "Blueberry")]])
        agent.submit("Hover over Blueberry")
        for _ in 0..<100 where agent.busy { try await Task.sleep(for: .milliseconds(10)) }
        let hover = try XCTUnwrap(agent.review)
        XCTAssertEqual(hover.actions, [Action(.hover, "Blueberry")])
        XCTAssertEqual(plans.count, 1)
        agent.requestAlwaysAllow(for: hover.id)
        let warning = try XCTUnwrap(agent.warning)
        agent.acknowledgeWarning(warning.id, understood: true)
        agent.enableAlwaysAllow(warning.id)
        for _ in 0..<100 where agent.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(plans.count, 2)
        XCTAssertEqual(plans.last, hover.actions)
        agent.submit(request)
        for _ in 0..<100 where agent.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNil(agent.review)
        XCTAssertEqual(plans.count, 3)
        XCTAssertEqual(plans.last, plans.first)
    }

    /// Use synthetic screens to cover a left-hand monitor and a vertically
    /// stacked neighbor. The top-left point belongs to exactly one screen, and
    /// neither right nor bottom boundary should wrap back onto that screen.
    func testDisplayEdgesAndNegativeOrigins() throws {
        let left = CGRect(x: -1200, y: 150, width: 1200, height: 900)
        let above = left.offsetBy(dx: 0, dy: left.height)
        let origin = try XCTUnwrap(Landmark.position("0, 0", on: left, cursor: .zero)).centerPoint
        XCTAssertTrue(left.containsHotspot(origin))
        XCTAssertFalse(above.containsHotspot(origin))
        XCTAssertFalse(left.containsHotspot(CGPoint(x: left.maxX, y: left.midY)))
        XCTAssertFalse(left.containsHotspot(CGPoint(x: left.midX, y: left.minY)))
        XCTAssertThrowsError(try Landmark.position("1200, 100", on: left, cursor: .zero))
        for point in [origin, left.centerPoint, CGPoint(x: left.maxX - 1, y: left.minY + 1)] {
            let panel = CGRect(origin: CursorView.origin(for: point, on: left), size: CursorView.size)
            XCTAssertTrue(left.contains(panel))
            XCTAssertTrue(panel.containsHotspot(point))
        }
    }

    /// Check the actual AppKit panel, tip, click-through behavior and pressed
    /// feedback. The optional NOVA_RENDER directory receives only this view's
    /// transparent contents, never a capture of the user's desktop.
    func testCursorPanelAndInkAreIndependent() async throws {
        _ = NSApplication.shared
        try XCTSkipUnless(DesktopSession.unlocked, "An unlocked display is required to show the cursor.")
        let display = try XCTUnwrap(Overlay.display).frame
        let desktop = Desktop()
        defer { desktop.overlay.clear() }
        var target: Target?
        _ = try await desktop.run(.init(.moveCursor, "120, 200"), target: &target, appendMark: false)
        let expected = CGPoint(x: display.minX + 120, y: display.maxY - 200)
        XCTAssertEqual(desktop.overlay.cursorPosition, expected)
        let window = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.contentView is CursorView })
        let view = try XCTUnwrap(window.contentView as? CursorView)
        XCTAssertEqual(window.convertPoint(toScreen: view.tip), expected)
        XCTAssertTrue(window.ignoresMouseEvents)
        XCTAssertFalse(window.canBecomeKey)
        XCTAssertFalse(window.canBecomeMain)
        XCTAssertTrue(window.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(window.collectionBehavior.contains(.fullScreenAuxiliary))
        XCTAssertTrue(desktop.overlay.marks.isEmpty)
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        if let path = ProcessInfo.processInfo.environment["NOVA_RENDER"] {
            let file = URL(fileURLWithPath: path).appending(path: "cursor.png")
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: file)
        }
        desktop.overlay.acknowledgeInput()
        XCTAssertTrue(view.pressed)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertFalse(view.pressed)
        _ = try await desktop.run(.init(.circle, "your cursor"), target: &target, appendMark: false)
        XCTAssertEqual(desktop.overlay.marks.first?.bounds.centerPoint, expected)
        _ = try await desktop.run(.init(.hideCursor), target: &target, appendMark: false)
        XCTAssertFalse(window.isVisible)
        XCTAssertNil(desktop.overlay.cursorPosition)
        XCTAssertEqual(desktop.overlay.marks.count, 1)
        _ = try await desktop.run(.init(.moveCursor), target: &target, appendMark: false)
        XCTAssertEqual(desktop.overlay.cursorPosition, display.centerPoint)
        desktop.overlay.togglePen()
        XCTAssertNil(desktop.overlay.cursorPosition)
        XCTAssertTrue(desktop.overlay.drawing)
        do {
            try await desktop.overlay.moveCursor(to: expected)
            XCTFail("Drawing mode cannot host a second active pointer")
        } catch is NovaError {}
    }

    /// Clear mid-flight and wait for the old task to finish. A motion-reduced
    /// Mac may finish immediately. Neither path can revive the dismissed panel.
    /// Also cover manual-only lifetime, normal expiration and task cancellation.
    func testCursorDismissalAndExpiry() async throws {
        _ = NSApplication.shared
        try XCTSkipUnless(DesktopSession.unlocked, "An unlocked display is required to show the cursor.")
        let display = try XCTUnwrap(Overlay.display).frame
        let overlay = Overlay()
        defer { overlay.clear() }
        overlay.seconds = 0
        let edge = CGPoint(x: display.minX, y: display.maxY)
        let move = Task { try await overlay.moveCursor(to: edge) }
        try await Task.sleep(for: .milliseconds(50))
        overlay.clear()
        _ = await move.result
        XCTAssertNil(overlay.cursorPosition)
        XCTAssertFalse(NSApp.windows.contains { $0.isVisible && $0.contentView is CursorView })
        let canceled = Task { try await overlay.moveCursor(to: edge) }
        canceled.cancel()
        do {
            try await canceled.value
            XCTFail("Pre-canceled work cannot show a pointer")
        } catch is CancellationError {}
        try await overlay.moveCursor(to: edge)
        XCTAssertEqual(overlay.cursorPosition, edge)
        // Verify the hosted tip as well as stored geometry. AppKit window
        // constraints must not push the panel away from a top-row request.
        let window = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.contentView is CursorView })
        let pointer = try XCTUnwrap(window.contentView as? CursorView)
        XCTAssertTrue(pointer.bounds.containsHotspot(pointer.tip))
        XCTAssertEqual(window.convertPoint(toScreen: pointer.tip), edge)
        let revision = overlay.revision
        overlay.seconds = 1
        try await overlay.moveCursor(to: display.centerPoint)
        XCTAssertNotEqual(overlay.revision, revision)
        XCTAssertEqual(overlay.cursorPosition, display.centerPoint)
        try await Task.sleep(for: .milliseconds(1200))
        XCTAssertNil(overlay.cursorPosition)
        XCTAssertFalse(NSApp.windows.contains { $0.isVisible && $0.contentView is CursorView })
    }
}
