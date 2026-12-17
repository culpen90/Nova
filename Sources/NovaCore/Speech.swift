import Foundation
import LocalSpeech

public struct NovaError: LocalizedError {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}

/// One instance belongs to one serial audio queue. Audio stays in memory.
public final class SpeechStream {
    private let engine: OpaquePointer
    private var buffer = [Float]()
    private var lead = [Float]()
    private var utterance = [Float]()
    private var consecutive = 0
    private var silence = 0
    private var spoken = 0
    private let frameSize = 512 // 32 ms at 16 kHz

    public init(directory: URL) throws {
        guard let decoder = nova_create(directory.appending(path: "base.en.bin").path,
                                        directory.appending(path: "silero.bin").path) else {
            throw NovaError("Couldn’t load the local speech models. Rebuild Nova with Scripts/build.sh.")
        }
        engine = decoder
    }

    deinit { nova_destroy(engine) }

    public enum Event {
        case started, recognizing, transcript(String), empty, tooLong
    }

    public func reset() {
        buffer.removeAll()
        resetPhrase()
    }

    private func resetPhrase() {
        lead.removeAll()
        utterance.removeAll()
        consecutive = 0
        silence = 0
        spoken = 0
        nova_reset(engine)
    }

    public func accept(_ pcm: [Float], event: (Event) -> Void) throws {
        buffer.append(contentsOf: pcm)
        var offset = 0
        while buffer.count - offset >= frameSize {
            let end = offset + frameSize
            let score = buffer.withUnsafeBufferPointer { nova_detect(engine, $0.baseAddress! + offset) }
            guard score >= 0 else { throw NovaError("Speech detection stopped. Restart voice mode.") }
            let frame = buffer[offset..<end]
            offset = end
            if utterance.isEmpty {
                lead.append(contentsOf: frame)
                if lead.count > 12 * frameSize { lead.removeFirst(frameSize) }
                consecutive = score >= 0.5 ? consecutive + 1 : 0
                if consecutive == 3 {
                    utterance = lead
                    spoken = 3
                    event(.started)
                }
                continue
            }
            utterance.append(contentsOf: frame)
            if score > 0.33 { spoken += 1; silence = 0 } else { silence += 1 }
            // Drop an overlong turn in its entirety, never execute an incomplete fragment.
            if utterance.count > 26 * 16000 {
                event(.tooLong)
                reset()
                return
            }
            if silence >= 24 {
                if spoken >= 5 {
                    event(.recognizing)
                    guard let decoded = nova_transcribe(engine, utterance, Int32(utterance.count)) else {
                        throw NovaError("Couldn’t transcribe that turn.")
                    }
                    let text = String(cString: decoded).trimmingCharacters(in: .whitespacesAndNewlines)
                    free(decoded)
                    event(text.isEmpty ? .empty : .transcript(text))
                } else {
                    event(.empty)
                }
                resetPhrase()
            }
        }
        buffer.removeFirst(offset)
    }
}
