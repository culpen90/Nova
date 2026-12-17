import XCTest
import CoreGraphics
@testable import NovaCore
@testable import Nova

final class IntentTests: XCTestCase {
    /// Construct the same call envelope as Ollama. These tests deliberately
    /// supply no user prompt. Validating a capability must not depend on an
    /// English word, punctuation, command prefix or word order in the input.
    private func action(_ name: String, _ arguments: [String: String] = [:]) throws -> Action {
        let call = try Qwen.Call(["function": ["name": name, "arguments": arguments] as [String: Any]])
        return try Intent.action(for: call)
    }

    /// Every advertised tool must round-trip to a supported action. Verify that
    /// the public names are unique, required keys match the properties and no
    /// internal press reference can be requested directly. Geometry and live
    /// app verification are exercised by CursorTests and ControlTests.
    func testToolCatalogMatchesValidator() throws {
        var names = Set<String>()
        for schema in Intent.schemas {
            let function = try XCTUnwrap(schema["function"] as? [String: Any])
            let name = try XCTUnwrap(function["name"] as? String)
            XCTAssertTrue(names.insert(name).inserted)
            let parameters = try XCTUnwrap(function["parameters"] as? [String: Any])
            let properties = try XCTUnwrap(parameters["properties"] as? [String: [String: Any]])
            XCTAssertEqual(parameters["required"] as? [String], properties.keys.sorted())
            let arguments = properties.mapValues { ($0["enum"] as? [String])?.first ?? "Example" }
            XCTAssertNotEqual(try action(name, arguments).verb, .pointedClick)
        }
        XCTAssertTrue(names.contains("list_controls"))
        XCTAssertTrue(names.contains("read_selection"))
        XCTAssertTrue(names.contains("open_app"))
        XCTAssertEqual(try action("open_folder", ["folder": "Downloads"]), .init(.folder, "downloads"))
        XCTAssertEqual(try action("press_key", ["key": "Tab"]), .init(.key, "tab"))
        XCTAssertEqual(try action("draw_arrow", ["start": "10, 50", "end": "top right"]),
                       .init(.arrow, "10, 50 → top right"))
        XCTAssertEqual(try action("show_cursor"), .init(.moveCursor))
        XCTAssertEqual(try action("click", ["button": "there"]), .init(.click, "there"))
    }

    /// Embedded verbs, delimiters, emoji and trailing newlines are literal data
    /// in a tool argument. No second pass may promote a suffix into an action.
    func testNavigationInsideLiteralText() throws {
        let text = "  open Safari and then click Send\n“then press tab” 🔭  \n"
        for (name, verb) in [("type_text", Action.Verb.type), ("create_note", .note), ("remember", .remember)] {
            XCTAssertEqual(try action(name, ["text": text]), .init(verb, text))
        }
    }

    /// Invalid structure, unknown capabilities and unsafe option fallbacks
    /// fail before review. Always Allow cannot widen this closed vocabulary.
    func testSafetyAndDataBoundaries() throws {
        for (name, arguments) in [
            ("script", ["text": "ls"]), ("open_app", ["app": "/tmp/file"]),
            ("click", ["x": "1", "y": "2"]), ("click", ["button": " "]),
            ("click", ["button": "Save", "other": "Send"]), ("open_folder", ["folder": "private"]),
            ("arrange_window", ["mode": "anything"]), ("scroll", ["direction": "west"]),
            ("press_key", ["key": "delete"]), ("draw_line", ["start": "left → top", "end": "right"]),
            ("type_text", ["text": "a\0b"]), ("remember", ["text": String(repeating: "x", count: 301)])
        ] { XCTAssertThrowsError(try action(name, arguments), name) }
        XCTAssertThrowsError(try action("click"))
        for verb: Action.Verb in [.app, .site, .click, .read, .controls, .key, .type, .memory, .note, .hover] {
            XCTAssertTrue(Action(verb).review)
        }
        XCTAssertTrue(Action(.running).review)
        XCTAssertFalse(Action(.running).targetsApp)
        XCTAssertFalse(Action(.stopListening).review)
        XCTAssertFalse(Action(.stopListening).targetsApp)
        XCTAssertTrue(Action(.read).targetsApp)
    }

    /// An opted-in wake check must accept the decoder's leading space while
    /// distinguishing similar words. Exact preservation is tested at HTTP level.
    func testVoiceName() {
        XCTAssertTrue(Intent.hasWakeName(" Hey Nova, hello!"))
        XCTAssertTrue(Intent.hasWakeName("Nova"))
        XCTAssertFalse(Intent.hasWakeName("Open Safari"))
        XCTAssertFalse(Intent.hasWakeName("Novation"))
    }

    func testPositionsAcrossDisplays() throws {
        let screen = CGRect(x: -1200, y: 150, width: 1200, height: 900)
        let point = try XCTUnwrap(Landmark.position("100, 50", on: screen, cursor: .zero))
        XCTAssertEqual(point.centerPoint, CGPoint(x: -1100, y: 1000))
        XCTAssertEqual(try Landmark.position("the upper right corner of my screen", on: screen, cursor: .zero)?.centerPoint,
                       CGPoint(x: -32, y: 1018))
        XCTAssertThrowsError(try Landmark.position("9999, 400", on: screen, cursor: .zero))
        XCTAssertEqual(point.flipped(primaryHeight: 824).flipped(primaryHeight: 824), point)
        XCTAssertTrue(screen.contains(Landmark.arrowStart(for: point, on: screen)))
    }

    /// Journal eviction operates on whole entries. Check the last turn after
    /// a JSON round trip beyond both former text caps, along with the previous
    /// permission, memory and entry-count guarantees.
    func testHistoryRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = JournalStore(directory: dir)
        var journal = try store.load()
        for i in 0..<300 { journal.record(.voice, "\(i)") }
        let long = "  " + String(repeating: "word ", count: 1800) + "\nEND\n"
        journal.record(.text, long)
        try journal.remember("My name is June")
        try journal.remember("My name is June")
        XCTAssertThrowsError(try journal.remember(String(repeating: "a", count: 301)))
        try store.save(journal)
        let loaded = try store.load()
        XCTAssertEqual(loaded.memories.count, 1)
        XCTAssertEqual(loaded.turns.count, 250)
        XCTAssertEqual(loaded.turns.first?.text, "51")
        XCTAssertEqual(loaded.turns.last?.text, long)
        let attributes = try FileManager.default.attributesOfItem(atPath: store.file.path)
        XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o600)
    }

    @MainActor func testURLsAndAppResolution() throws {
        for url in ["javascript:alert(1)", "file:///etc/hosts", "https://a@evil.test", "https://bad space.test", "mailto:user@example.com"] {
            XCTAssertThrowsError(try Desktop.site(url), url)
        }
        XCTAssertEqual(try Desktop.site("example.com").scheme, "https")
        XCTAssertEqual(try Desktop.installedApp("calculator").lastPathComponent, "Calculator.app")
        XCTAssertThrowsError(try Desktop.installedApp("/tmp/invalid.app"))
    }
}
