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
    /// The total capture window includes retained lead-in and trailing silence.
    /// Share this duration with the UI so rejection always states the real limit.
    public static let maximumSeconds = 90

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

    /// Consume mono 16 kHz Float PCM on the owning serial audio queue.
    /// Silero reads 512 samples per frame (32 ms). Allow a short thinking pause
    /// inside a complex request, then decode the entire utterance as one turn.
    /// A 90-second backstop bounds the in-memory samples to about 5.8 MB and
    /// rejects the whole turn instead of submitting a partial instruction.
    /// Native errors throw. Copy the returned C string before freeing it and
    /// use trimming solely to detect empty speech, never to change the result.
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
            if utterance.count > Self.maximumSeconds * 16000 {
                event(.tooLong)
                reset()
                return
            }
            // 38 quiet frames are 1.216 seconds, enough for a brief mid-sentence pause.
            if silence >= 38 {
                if spoken >= 5 {
                    event(.recognizing)
                    guard let decoded = nova_transcribe(engine, utterance, Int32(utterance.count)) else {
                        throw NovaError("Couldn’t transcribe that turn.")
                    }
                    let text = String(cString: decoded)
                    free(decoded)
                    event(text.trimmed.isEmpty ? .empty : .transcript(text))
                } else {
                    event(.empty)
                }
                resetPhrase()
            }
        }
        buffer.removeFirst(offset)
    }
}
