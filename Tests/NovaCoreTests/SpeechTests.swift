import XCTest
@testable import NovaCore

final class SpeechTests: XCTestCase {
    /// Synthesize mono 16 kHz PCM in a private temporary file. Keep the voice
    /// and format fixed for the local Whisper model and remove the file even
    /// on decode failure. This exercises no device input or speaker output.
    private func samples(for phrase: String) throws -> [Float] {
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        let wav = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: wav) }
        say.arguments = ["-v", "Samantha", "-o", wav.path, "--data-format=LEI16@16000",
                         phrase]
        try say.run()
        say.waitUntilExit()
        XCTAssertEqual(say.terminationStatus, 0)
        let data = try Data(contentsOf: wav)
        let start = try XCTUnwrap(data.range(of: Data("data".utf8))).upperBound + 4
        return data[start...].withUnsafeBytes { bytes in
            bytes.bindMemory(to: Int16.self).map { Float($0) / 32768 }
        }
    }

    /// Use the same pinned models as Nova. A fresh decoder per case isolates
    /// VAD state, while the short-turn case exercises reset between phrases.
    private func decoder() throws -> SpeechStream {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try SpeechStream(directory: root.appending(path: ".models"))
    }

    /// Two separate requests separated by silence must still produce two
    /// independent transcripts after extending the mid-sentence pause.
    func testLocalSpeech() throws {
        let stream = try decoder()
        let samples = try samples(for: "Hey Nova, can you open Calculator for me?")
        var words = [String]()
        var starts = 0
        for _ in 0..<2 {
            let audio = [Float](repeating: 0, count: 16000) + samples + [Float](repeating: 0, count: 24000)
            for i in stride(from: 0, to: audio.count, by: 883) {
                try stream.accept(Array(audio[i..<min(audio.count, i+883)])) { event in
                    if case let .transcript(text) = event { words.append(text.lowercased()) }
                    if case .started = event { starts += 1 }
                }
            }
        }
        XCTAssertEqual(starts, 2)
        XCTAssertEqual(words.count, 2)
        for phrase in words { XCTAssertTrue(phrase.contains("open calculator"), phrase) }
    }

    /// Cross the former 26-second cutoff and Whisper's first decoding window.
    /// Check distinctive words at both ends of the same utterance, allowing for
    /// differences in punctuation and case. A split, dropped tail or overlong
    /// event fails without ever executing the example instructions.
    func testLongSpokenRequestKeepsBeginningAndEnd() throws {
        let stream = try decoder()
        let speech = try samples(for: """
        If the calculator is already open, please leave it just as it is. If it is closed, I want you to open it, \
        and then we can work on a few numbers together. I would also like to go through my notes from the meeting \
        and find the part about next year. We had an idea for a project that would help people learn about the \
        night sky. We talked about a small telescope and a trip to a nearby park. The park is far from the city \
        and it gets very dark at night. We could bring a few blankets and a camera and spend the evening there. \
        I want to know what we can see at this time of year. When you are done, please tell me about the stars.
        """)
        XCTAssertGreaterThan(speech.count, 30 * 16000)
        var results = [String]()
        try stream.accept(speech + Array(repeating: 0, count: 32000)) { event in
            if case .tooLong = event { XCTFail("Rejected a valid long request") }
            if case .transcript(let text) = event { results.append(text.lowercased()) }
        }
        XCTAssertEqual(results.count, 1)
        let text = try XCTUnwrap(results.first)
        XCTAssertTrue(text.contains("calculator"), text)
        XCTAssertTrue(text.contains("stars"), text)
    }
}
