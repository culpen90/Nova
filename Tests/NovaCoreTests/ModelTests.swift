import XCTest
import AppKit
import AVFoundation
@testable import NovaCore
@testable import Nova

final class ModelTests: XCTestCase {
    private func live() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["NOVA_LIVE"] == "1", "Set NOVA_LIVE=1 to run the local Ollama tests")
    }

    func testDecisionsOnQwen() async throws {
        try live()
        let model = Qwen()
        let loaded = try await model.available()
        XCTAssertTrue(loaded)
        let cases: [(String, Qwen.Context, Bool)] = [
            ("okay", .conversation, false), ("Thank you.", .conversation, false),
            ("Open Calculator", .action, false), ("Point at the top left", .mark, false),
            ("What is a rainbow?", .conversation, true), ("Hello!", .conversation, true),
            ("how are you?", .conversation, true), ("What time is it?", .info, true),
            ("What can you do?", .info, true), ("Find settings", .failure, true),
            ("No need to reply", .conversation, false),
            ("Tell me a joke", .conversation, true), ("um", .conversation, false),
            ("what did I just say?", .conversation, true)
        ]
        for (prompt, context, expected) in cases {
            let verdict = try await model.needsReply(prompt, context: context)
            XCTAssertEqual(verdict, expected, prompt)
        }
        let reply = try await model.answer("Explain what a rainbow is in one short sentence.", history: Journal())
        XCTAssertFalse(reply.isEmpty)
        XCTAssertFalse(reply.contains("<think>"))
    }

    func testGuideOnlySelectsProvidedControls() async throws {
        try live()
        let model = Qwen()
        let labels = ["Back", "Forward", "Downloads", "Refresh", "Share", "Mute", "Compose", "Search", "Trash", "Close"]
        let chosen = try await model.suggestLabel(for: "make a new email", labels: labels)
        XCTAssertEqual(chosen, "Compose")
        let missing = try await model.suggestLabel(for: "buy flowers", labels: labels)
        XCTAssertNil(missing)
        let invalid = try await model.suggestLabel(for: "play music", labels: [])
        XCTAssertNil(invalid)
    }

    func testModelCanSuggestAnApp() async throws {
        try live()
        let model = Qwen()
        let result = try await model.propose("I’d like to use Calculator")
        XCTAssertEqual(result, Action(.app, "Calculator"))
    }

    @MainActor
    func testAgentLoopAndStop() async throws {
        try live()
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let store = JournalStore(directory: dir)
        let agent = Agent(store: store, defaults: defaults)
        func idle() async throws {
            let end = Date.now.addingTimeInterval(45)
            while agent.busy, Date.now < end { try await Task.sleep(for: .milliseconds(30)) }
            XCTAssertFalse(agent.busy)
            XCTAssertNil(agent.problem)
        }
        defer { agent.stopAll() }
        agent.submit("Okay, thanks!")
        try await idle()
        XCTAssertEqual(agent.journal.turns.map(\.kind), [.text])
        agent.voice.onText?("Hey Nova, what is a rainbow?")
        try await idle()
        XCTAssertEqual(agent.journal.turns.suffix(2).map(\.kind), [.voice,.reply])
        agent.submit("Draw a line from 20, 20 to 80, 80")
        try await idle()
        if DesktopSession.unlocked {
            XCTAssertEqual(agent.desktop.overlay.marks.count, 1)
        } else {
            XCTAssertTrue(agent.desktop.overlay.marks.isEmpty)
            XCTAssertTrue(agent.journal.turns.contains { $0.kind == .issue && $0.text.contains("locked") })
        }
        agent.submit("Type this is only a test")
        try await idle()
        XCTAssertNotNil(agent.review)
        agent.decline()
        XCTAssertNil(agent.review)
        agent.submit("Remember that my dog is named Dot")
        try await idle()
        XCTAssertEqual(try store.load().memories, ["my dog is named Dot"])
        agent.submit("Tell me a very long story.")
        agent.submit("open Calculator")
        agent.stopAll()
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertFalse(agent.busy)
        XCTAssertTrue(agent.queue.isEmpty)
        XCTAssertTrue(agent.desktop.overlay.marks.isEmpty)
        XCTAssertEqual(agent.journal.turns.last?.text, "Stopped.")
        agent.saveHistory = false
        XCTAssertTrue(try store.load().turns.isEmpty)
        XCTAssertEqual(try store.load().memories, ["my dog is named Dot"])
        agent.forget("my dog is named Dot")
        XCTAssertTrue(try store.load().memories.isEmpty)
    }

    func testMicFormatPipelineFromSyntheticAudio() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2))
        let result = expectation(description: "Transcribed a stereo turn")
        let lane = try AudioLane(format: format, models: root.appending(path: ".models")) { event in
            switch event {
            case .success(.transcript(let text)):
                XCTAssertTrue(text.lowercased().contains("calculator"), text)
                result.fulfill()
            case .failure(let error): XCTFail(error.localizedDescription)
            default: break
            }
        }
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: file) }
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        say.arguments = ["-v", "Samantha", "-o", file.path, "--data-format=LEI16@48000", "Could you open Calculator for me?"]
        try say.run()
        say.waitUntilExit()
        let audio = try AVAudioFile(forReading: file)
        let source = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.length)))
        try audio.read(into: source)
        XCTAssertEqual(audio.processingFormat.sampleRate, 48000)
        let mono = Array(UnsafeBufferPointer(start: source.floatChannelData![0], count: Int(source.frameLength)))
        let data = mono + Array(repeating: Float.zero, count: 48000 * 2)
        for i in stride(from: 0, to: data.count, by: 4096) {
            let size = min(data.count - i, 4096)
            let input = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(size)))
            input.frameLength = AVAudioFrameCount(size)
            data.withUnsafeBufferPointer { samples in
                for channel in 0..<2 {
                    input.floatChannelData![channel].update(from: samples.baseAddress! + i, count: size)
                }
            }
            lane.enqueue(input)
        }
        await fulfillment(of: [result], timeout: 25)
        withExtendedLifetime(lane) {}
    }
}
