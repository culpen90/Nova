import XCTest
import AppKit
import AVFoundation
@testable import NovaCore
@testable import Nova

final class ModelTests: XCTestCase {
    private func live() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["NOVA_LIVE"] == "1", "Set NOVA_LIVE=1 to run the local Ollama tests")
    }

    /// Opt in to an actual Ollama conversation using invented data. A natural
    /// question should produce an answer with no desktop dispatch. Structured
    /// tool behavior is tested with controlled responses, independent of which
    /// words this particular small model generates.
    func testLocalQwenConversation() async throws {
        try live()
        let client = Qwen()
        let installed = try await client.installedModel()
        let model = try XCTUnwrap(installed)
        let answer = try await client.chat([.user("Explain what a rainbow is in one short sentence.")], model: model)
        XCTAssertFalse(answer.content.trimmed.isEmpty)
        XCTAssertTrue(answer.calls.isEmpty)
    }

    /// Let the real model choose an action from the tools but never execute it.
    /// This exercises Ollama's installed chat template and the wire decoder.
    /// A prose answer alone is insufficient evidence of a usable tool call.
    func testLocalQwenToolCall() async throws {
        try live()
        let client = Qwen()
        let installed = try await client.installedModel()
        let answer = try await client.chat([.user("Open Calculator")], model: XCTUnwrap(installed))
        let actions = try answer.calls.map(Intent.action)
        XCTAssertEqual(actions.map(\.verb), [.app])
        XCTAssertEqual(actions.first?.value.lowercased(), "calculator")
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
