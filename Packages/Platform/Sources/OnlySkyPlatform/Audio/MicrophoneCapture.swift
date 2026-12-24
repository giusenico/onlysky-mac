import AVFoundation
import Foundation
import OnlySkyContract

/// `AudioCapturing` with `AVAudioEngine`: the default input converted to 16 kHz mono Float32 and
/// delivered in 40 ms chunks (640 samples); on `stop()` the incomplete tail is delivered too.
///
/// `start()` throws `PlatformError.permissionMissing(.microphone)` unless access is already granted:
/// it never triggers the permission prompt (`Permissions.requestMicrophone()` does, from onboarding).
/// If the input device changes mid-capture the stream ends: the engine is stopped and released on a
/// private serial queue, never inside the engine's own notification callback (which would deadlock).
public final class MicrophoneCapture: AudioCapturing, @unchecked Sendable {
    public static let sampleRate: Double = 16_000
    /// 40 ms at 16 kHz.
    public static let chunkSamples = 640

    private let lock = NSLock()
    /// Where a configuration change stops the capture, off the engine's internal queue.
    private let controlQueue = DispatchQueue(label: "OnlySky.MicrophoneCapture.control")
    private var engine: AVAudioEngine?
    private var converter: AVAudioConverter?
    private var continuation: AsyncStream<[Float]>.Continuation?
    private var chunker = SampleChunker(chunkSize: MicrophoneCapture.chunkSamples)
    private var configurationObserver: NSObjectProtocol?
    /// Incremented by every `start()`: delayed stops (configuration change, an old stream ending)
    /// only stop the capture they belong to.
    private var generation = 0

    public init() {}

    deinit {
        stop()
    }

    public func start() throws -> AsyncStream<[Float]> {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw PlatformError.permissionMissing(.microphone)
        }
        stop()

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw PlatformError.audioUnavailable(tr("nessun dispositivo di ingresso", "no input device"))
        }
        guard let outputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Self.sampleRate, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
            throw PlatformError.audioUnavailable(tr("conversione a 16 kHz mono non disponibile", "can’t convert to 16 kHz mono"))
        }
        converter.downmix = true

        let (stream, continuation) = AsyncStream<[Float]>.makeStream(bufferingPolicy: .unbounded)
        let session = lock.withLock { () -> Int in
            generation += 1
            self.engine = engine
            self.converter = converter
            self.continuation = continuation
            self.chunker = SampleChunker(chunkSize: Self.chunkSamples)
            return generation
        }

        // Before the engine starts: a device that changes meanwhile would leave a capture that never delivers anything.
        let observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            // Posted on the engine's internal queue: stopping (and releasing) the engine here can
            // deadlock, so hop to the control queue first.
            // A newer capture may have started by the time this runs: stop only this one.
            self?.controlQueue.async { [weak self] in self?.stop(session: session) }
        }
        lock.withLock { configurationObserver = observer }

        input.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            self?.process(buffer, to: outputFormat)
        }
        engine.prepare()
        do {
            // On the control queue, so a change noticed while it starts stops it afterwards, not halfway.
            try controlQueue.sync { try engine.start() }
        } catch {
            NotificationCenter.default.removeObserver(observer)
            input.removeTap(onBus: 0)
            lock.withLock {
                self.engine = nil
                self.converter = nil
                self.continuation = nil
                self.configurationObserver = nil
            }
            continuation.finish()
            throw PlatformError.audioUnavailable(error.localizedDescription)
        }

        continuation.onTermination = { [weak self] _ in self?.stop(session: session) }
        return stream
    }

    public func stop() {
        stop(session: nil)
    }

    /// Stops the capture; with `session`, only if that capture is still the current one.
    private func stop(session: Int?) {
        typealias State = (AVAudioEngine?, AsyncStream<[Float]>.Continuation?, [Float]?, NSObjectProtocol?)
        let state = lock.withLock { () -> State? in
            if let session, session != generation { return nil }
            defer {
                self.engine = nil
                self.converter = nil
                self.continuation = nil
                self.configurationObserver = nil
            }
            return (self.engine, self.continuation, chunker.flush(), configurationObserver)
        }
        guard let (engine, continuation, tail, observer) = state else { return }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        if let tail { continuation?.yield(tail) }
        continuation?.finish()
    }

    /// Runs on the tap's thread: resample to 16 kHz mono and emit complete 40 ms chunks.
    private func process(_ buffer: AVAudioPCMBuffer, to outputFormat: AVAudioFormat) {
        guard let converter = lock.withLock({ self.converter }), buffer.frameLength > 0 else { return }
        let ratio = outputFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return }

        var supplied = false
        var error: NSError?
        // The same converter is reused across buffers, so the resampler keeps its state: input is
        // handed over once and then reported as "no data now", never as end of stream.
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if supplied {
                inputStatus.pointee = .noDataNow
                return nil
            }
            supplied = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, output.frameLength > 0, let channel = output.floatChannelData?[0] else { return }
        let samples = Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
        let (chunks, continuation) = lock.withLock { (chunker.append(samples), self.continuation) }
        for chunk in chunks {
            continuation?.yield(chunk)
        }
    }
}
