import AVFoundation
import Observation
import NovaCore

/// Conversion and inference run serially off the audio callback and main thread.
final class AudioLane: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.nova.voice", qos: .userInitiated)
    private let converter: AVAudioConverter
    private let target: AVAudioFormat
    private let speech: SpeechStream
    private let available = DispatchSemaphore(value: 96)
    private let receive: @Sendable (Result<SpeechStream.Event, Error>) -> Void

    init(format: AVAudioFormat, models: URL, receive: @escaping @Sendable (Result<SpeechStream.Event, Error>) -> Void) throws {
        guard let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: format, to: output) else {
            throw NovaError("The microphone’s audio format isn’t supported.")
        }
        self.converter = converter
        self.target = output
        self.speech = try SpeechStream(directory: models)
        self.receive = receive
    }

    func tap() -> AVAudioNodeTapBlock {
        { [weak self] buffer, _ in self?.enqueue(buffer) }
    }

    func enqueue(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0, available.wait(timeout: .now()) == .success else {
            receive(.failure(NovaError("Audio fell behind. Restart voice mode.")))
            return
        }
        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else {
            available.signal()
            return
        }
        copy.frameLength = buffer.frameLength
        let source = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        let dest = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for i in source.indices {
            if let src = source[i].mData, let dst = dest[i].mData {
                memcpy(dst, src, Int(min(source[i].mDataByteSize, dest[i].mDataByteSize)))
            }
        }
        // A stop can deallocate the lane with work still queued. Each block
        // owns its permit independently until it runs, even if the lane is gone.
        queue.async { [weak self, available] in
            defer { available.signal() }
            guard let self else { return }
            do {
                let count = Double(copy.frameLength) * 16000 / copy.format.sampleRate
                guard let output = AVAudioPCMBuffer(pcmFormat: self.target, frameCapacity: AVAudioFrameCount(count.rounded(.up)) + 128) else { return }
                var error: NSError?
                var sent = false
                let status = self.converter.convert(to: output, error: &error) { _, state in
                    if sent { state.pointee = .noDataNow; return nil }
                    state.pointee = .haveData
                    sent = true
                    return copy
                }
                if let error { throw error }
                guard status != .error, let samples = output.floatChannelData?[0] else {
                    throw NovaError("Couldn’t convert the mic input.")
                }
                let pcm = Array(UnsafeBufferPointer(start: samples, count: Int(output.frameLength)))
                try self.speech.accept(pcm) { self.receive(.success($0)) }
            } catch { self.receive(.failure(error)) }
        }
    }
}

@MainActor @Observable
final class Voice {
    enum Phase: String {
        case off = "Voice off", starting = "Starting voice…", listening = "Listening", hearing = "Hearing you", recognizing = "Transcribing…"
    }
    private(set) var phase: Phase = .off { didSet { onPhase?() } }
    var active: Bool { phase != .off }
    var problem: String?
    var onText: ((String) -> Void)?
    var onPhase: (() -> Void)?
    @ObservationIgnored private var session = UUID()
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var lane: AudioLane?
    @ObservationIgnored private var routeChange: NSObjectProtocol?

    func stop() {
        session = UUID()
        if let routeChange { NotificationCenter.default.removeObserver(routeChange) }
        routeChange = nil
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        engine = nil
        lane = nil
        phase = .off
    }

    /// Starting creates a fresh capture generation. Stopping invalidates it,
    /// so pending recognitions cannot submit after cancellation. Forward each
    /// complete transcript unchanged on the main actor. An overlong turn stops
    /// capture and requires a fresh start to avoid sending only its tail.
    func toggle() {
        if active { stop(); return }
        guard DesktopSession.unlocked else { return }
        let id = UUID()
        session = id
        problem = nil
        phase = .starting
        Task {
            let granted = await AVCaptureDevice.requestAccess(for: .audio)
            guard id == session else { return }
            guard granted else {
                problem = "Allow Microphone access for Nova in System Settings → Privacy & Security."
                stop()
                return
            }
            do {
                let audio = AVAudioEngine()
                let format = audio.inputNode.outputFormat(forBus: 0)
                guard format.sampleRate > 0, format.channelCount > 0 else { throw NovaError("Connect a microphone and try again.") }
                guard let models = Bundle.main.resourceURL else { throw NovaError("Missing voice resources.") }
                let receive: @Sendable (Result<SpeechStream.Event, Error>) -> Void = { [weak owner = self] result in
                    Task { @MainActor [weak self = owner] in
                        guard let self, self.session == id else { return }
                        switch result {
                        case .success(.started): self.phase = .hearing
                        case .success(.recognizing): self.phase = .recognizing
                        case .success(.empty): self.phase = .listening
                        case .success(.tooLong):
                            self.problem = "That turn exceeded \(SpeechStream.maximumSeconds) seconds. Start voice again and try a shorter request."
                            self.stop()
                        case .success(.transcript(let text)):
                            self.phase = .listening
                            self.onText?(text)
                        case .failure(let error):
                            self.problem = error.localizedDescription
                            self.stop()
                        }
                    }
                }
                let worker = try await Task.detached(priority: .userInitiated) {
                    try AudioLane(format: format, models: models, receive: receive)
                }.value
                guard id == session else { return }
                try DesktopSession.requireUnlocked()
                let live = audio.inputNode.outputFormat(forBus: 0)
                guard live.isEqual(format) else { throw NovaError("The audio input changed. Start voice again.") }
                lane = worker
                engine = audio
                audio.inputNode.installTap(onBus: 0, bufferSize: 2048, format: nil, block: worker.tap())
                audio.prepare()
                try audio.start()
                phase = .listening
                routeChange = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                    object: audio, queue: .main) { [weak owner = self] _ in
                    MainActor.assumeIsolated {
                        guard let self = owner, self.session == id else { return }
                        self.problem = "The audio input changed. Start voice again."
                        self.stop()
                    }
                }
            } catch {
                guard id == session else { return }
                problem = error.localizedDescription
                stop()
            }
        }
    }
}
