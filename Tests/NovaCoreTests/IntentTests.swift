import XCTest
import CoreGraphics
@testable import NovaCore
@testable import Nova

final class IntentTests: XCTestCase {
    func testConversationalCommands() {
        let cases: [(String, Action)] = [
            ("Hey Nova, can you open Calculator for me?", Action(.app, "Calculator")),
            ("Please open my Downloads folder.", Action(.folder, "downloads")),
            ("Nova, please switch over to Google Chrome.", Action(.app, "Google Chrome")),
            ("Would you please open https://example.com/path?", Action(.site, "https://example.com/path")),
            ("what apps are running?", Action(.apps)),
            ("What time is it?", Action(.time)),
            ("Could you search the web for red pandas?", Action(.search,"red pandas")),
            ("Can you open a new tab?", Action(.key,"new tab")),
            ("what do you remember about me?", Action(.memory)),
            ("Read my selected text.", Action(.read)),
            ("Summarize what I selected", Action(.summarize)),
            ("Take a note saying Good afternoon.", Action(.note,"Good afternoon.")),
            ("Scroll down a bit", Action(.scroll,"down")),
            ("Snap this window to the right half of the screen", Action(.window,"right")),
            ("Click on the Share button", Action(.click,"Share")),
            ("press Tab", Action(.key,"tab")),
            ("List the buttons", Action(.controls)),
            ("What can you do?", Action(.help)),
            ("Open a browser", Action(.app, "browser")),
            ("Open YouTube", Action(.site, "youtube.com")),
            ("Go to example dot com", Action(.site, "example.com"))
        ]
        for (prompt, expected) in cases { XCTAssertEqual(Intent.parse(prompt), [expected], prompt) }
    }

    func testBrowserThenWebsite() {
        let examples: [(String, String, String)] = [
            ("open up chrome then go to github", "chrome", "github.com"),
            ("Hey Nova, open Google Chrome, and then go to GitHub.", "Google Chrome", "github.com"),
            ("Open Safari and go to example dot com", "Safari", "example.com"),
            ("Launch Chrome, then, please go to https://example.com/SomePage.", "Chrome", "https://example.com/SomePage"),
            ("Open Chrome, take me to YouTube", "Chrome", "youtube.com")
        ]
        for (prompt, app, site) in examples {
            XCTAssertEqual(Intent.parse(prompt), [Action(.app, app), Action(.site, site)], prompt)
        }
        XCTAssertEqual(Intent.parse("Open Chrome then go to GitHub then press Tab"),
                       [.init(.app, "Chrome"), .init(.site, "github.com"), .init(.key, "tab")])
        let five = "Open Chrome" + String(repeating: " then go to Gmail", count: 4)
        XCTAssertEqual(Intent.parse(five)?.count, 5)
        XCTAssertNil(Intent.parse(five + " then go to GitHub"))
    }

    func testNavigationInsideLiteralText() {
        let text = "open up chrome then go to github"
        XCTAssertEqual(Intent.parse("Type " + text), [Action(.type, text)])
        XCTAssertEqual(Intent.parse("Make a note saying " + text), [Action(.note, text)])
        XCTAssertEqual(Intent.parse("Remember that " + text), [Action(.remember, text)])
        XCTAssertEqual(Intent.parse("Open Notes then type “Wait then go to GitHub”"),
                       [.init(.app, "Notes"), .init(.type, "Wait then go to GitHub")])
        XCTAssertEqual(Intent.parse(#"Search for "how to sign in and go to GitHub""#),
                       [.init(.search, "how to sign in and go to GitHub")])
    }

    func testDrawingCommands() {
        let cases: [(String, Action)] = [
            ("Point to the microphone button", Action(.point, "microphone")),
            ("Where's the search field?", Action(.point, "search")),
            ("Show me where the settings button is", Action(.point, "settings")),
            ("Draw a circle around the Save button", Action(.circle, "Save")),
            ("Put a box around the cursor", Action(.box, "cursor")),
            ("Draw a line under Print", Action(.underline, "Print")),
            ("Draw an arrow from the top left to the bottom right.", Action(.arrow, "the top left → the bottom right")),
            ("Draw a line from 10, 50 to 250, 300", Action(.line, "10, 50 → 250, 300")),
            ("Draw a vertical line", Action(.line, "top → bottom")),
            ("start drawing", Action(.draw)),
            ("Draw me an arrow pointing to the top right", Action(.point, "top right")),
            ("Where do I click to write a new message?", Action(.guide, "write a new message")),
            ("Now click that.", Action(.click, "that")),
            ("clear the overlay", Action(.clear))
        ]
        for (prompt, expected) in cases { XCTAssertEqual(Intent.parse(prompt), [expected], prompt) }
    }

    func testSafetyAndDataBoundaries() {
        for text in ["How do I open Calculator?", "Don't click Share", "What if I open Settings?",
                     "Never launch Safari", "How are you?", "Where is Rome?", "Open /tmp/foo",
                     "Open javascript:foo", "Click", "press command delete", "Type", "remember"] {
            XCTAssertNil(Intent.parse(text), text)
        }
        XCTAssertEqual(Intent.parse("type open Safari and then click Send"), [Action(.type,"open Safari and then click Send")])
        XCTAssertEqual(Intent.parse("Remember that I love music and open Notes"), [Action(.remember,"I love music and open Notes")])
        XCTAssertNil(Intent.parse("open Notes and then type foo and press return"))
        XCTAssertEqual(Intent.parse("Open Notes and then type “Hello there!”"), [.init(.app,"Notes"), .init(.type,"Hello there!")])
        XCTAssertEqual(Intent.parse("Open Safari and scroll down"), [.init(.app,"Safari"), .init(.scroll,"down")])
        XCTAssertNil(Intent.checkedProposal("app|Safari", input: "I need help"))
        XCTAssertNil(Intent.checkedProposal("app|Safari", input: "Can you fire up Chrome?"))
        XCTAssertNil(Intent.checkedProposal("app|Safari", input: "Don't open Safari"))
        XCTAssertNil(Intent.checkedProposal("script|Terminal", input: "open Terminal"))
        XCTAssertEqual(Intent.checkedProposal("app|Calculator", input: "Try firing up Calculator"), .init(.app,"Calculator"))
        for command in ["click Close","type hello","search for cats","open example.com","read my selection","press return","make a note about golf"] {
            XCTAssertEqual(Intent.parse(command)?.first?.review, true, command)
        }
    }

    func testVoiceName() {
        XCTAssertEqual(Intent.voiceInput("Hey Nova, hello!", requireName: true), "hello!")
        XCTAssertNil(Intent.voiceInput("Open Safari", requireName: true))
        XCTAssertNil(Intent.voiceInput("Novation", requireName: true))
        XCTAssertEqual(Intent.voiceInput("Open Safari", requireName: false), "Open Safari")
        XCTAssertTrue(Intent.isStop("Nova, please stop listening."))
        XCTAssertFalse(Intent.isStop("When should I stop listening?"))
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

    func testHistoryRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = JournalStore(directory: dir)
        var journal = try store.load()
        for i in 0...300 { journal.record(.voice, "\(i)") }
        try journal.remember("My name is June")
        try journal.remember("My name is June")
        XCTAssertThrowsError(try journal.remember(String(repeating: "a", count: 301)))
        try store.save(journal)
        let loaded = try store.load()
        XCTAssertEqual(loaded.memories.count, 1)
        XCTAssertEqual(loaded.turns.count, 250)
        XCTAssertEqual(loaded.turns.first?.text, "51")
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
