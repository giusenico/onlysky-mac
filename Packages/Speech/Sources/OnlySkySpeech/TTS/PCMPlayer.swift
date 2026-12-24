import AVFoundation
import Synchronization

/// Plays mono Float32 PCM buffers back to back. Faked in tests so no audio plays.
protocol PCMPlaying: Sendable {
    /// Schedules `samples` after anything already scheduled and starts playback if needed. `onPlayed` is
    /// called once, when the samples have been played or playback was stopped.
    func schedule(_ samples: [Float], sampleRate: Double, onPlayed: @escaping @Sendable () -> Void) throws
    /// Stops playback at once and drops everything scheduled.
    func stop()
}

enum PCMPlayerError: Error {
    case bufferAllocationFailed
}

/// `AVAudioEngine` + `AVAudioPlayerNode` to the default output device. Output only: never touches the
/// microphone, so it triggers no permission prompt. Nothing is written to disk.
///
/// When the output configuration changes (AirPods connect, the default device switches), the engine stops
/// and pending "played" callbacks might never arrive. The player responds to
/// `AVAudioEngineConfigurationChange` by stopping the player node, which delivers those callbacks at once,
/// and reconnects the graph on the next `schedule`.
final class AVPCMPlayer: PCMPlaying {
    private struct Graph {
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        var format: AVAudioFormat?
        var needsReconnect = false
    }

    private let graph = Mutex(Graph())
    private let observer = Mutex<(any NSObjectProtocol)?>(nil)

    init() {
        let engineID = graph.withLock { ObjectIdentifier($0.engine) }
        let token = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil
        ) { [weak self] notification in
            guard let object = notification.object as AnyObject?, ObjectIdentifier(object) == engineID else { return }
            // Never take the graph lock on the posting thread, which might be inside an engine call we made.
            DispatchQueue.global(qos: .userInitiated).async { self?.configurationChanged() }
        }
        observer.withLock { $0 = token }
    }

    deinit {
        if let token = observer.withLock({ $0 }) { NotificationCenter.default.removeObserver(token) }
    }

    func schedule(_ samples: [Float], sampleRate: Double, onPlayed: @escaping @Sendable () -> Void) throws {
        guard !samples.isEmpty else {
            onPlayed()
            return
        }
        try graph.withLock { graph in
            let format = try Self.connect(&graph, sampleRate: sampleRate)
            guard
                let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
                let channel = buffer.floatChannelData?[0]
            else { throw PCMPlayerError.bufferAllocationFailed }
            buffer.frameLength = AVAudioFrameCount(samples.count)
            samples.withUnsafeBufferPointer { source in
                guard let base = source.baseAddress else { return }
                channel.update(from: base, count: samples.count)
            }
            if !graph.engine.isRunning { try graph.engine.start() }
            graph.player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { _ in onPlayed() }
            if !graph.player.isPlaying { graph.player.play() }
        }
    }

    func stop() {
        // AVAudioPlayerNode.stop() may call completion handlers synchronously; they never take this lock.
        graph.withLock { $0.player.stop() }
    }

    private func configurationChanged() {
        graph.withLock { graph in
            graph.player.stop()  // flushes pending completion handlers
            graph.needsReconnect = graph.format != nil
        }
        speechLog.info("Audio output configuration changed: playback stopped, reconnecting on the next chunk")
    }

    /// Attaches the player on first use and (re)connects it when the sample rate or the output configuration
    /// changes.
    private static func connect(_ graph: inout Graph, sampleRate: Double) throws -> AVAudioFormat {
        if let format = graph.format, format.sampleRate == sampleRate, !graph.needsReconnect { return format }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            throw PCMPlayerError.bufferAllocationFailed
        }
        if graph.format == nil {
            graph.engine.attach(graph.player)
        } else {
            graph.player.stop()
            graph.engine.stop()
        }
        graph.engine.connect(graph.player, to: graph.engine.mainMixerNode, format: format)
        graph.format = format
        graph.needsReconnect = false
        return format
    }
}
