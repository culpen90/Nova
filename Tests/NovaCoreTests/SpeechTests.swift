import XCTest
@testable import NovaCore

final class SpeechTests: XCTestCase {
    func testLocalSpeech() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let stream = try SpeechStream(directory: root.appending(path: ".models"))
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        let wav = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: wav) }
        say.arguments = ["-v", "Samantha", "-o", wav.path, "--data-format=LEI16@16000",
                         "Hey Nova, can you open Calculator for me?"]
        try say.run()
        say.waitUntilExit()
        XCTAssertEqual(say.terminationStatus, 0)
        let data = try Data(contentsOf: wav)
        let start = try XCTUnwrap(data.range(of: Data("data".utf8))).upperBound + 4
        let samples = data[start...].withUnsafeBytes { bytes in
            bytes.bindMemory(to: Int16.self).map { Float($0) / 32768 }
        }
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
}
