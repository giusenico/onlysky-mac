/// Turns per-chunk speech/non-speech decisions into "the speaker paused" events.
///
/// `feed` returns `true` exactly once when the non-speech accumulated since the last speech chunk reaches
/// `hangoverMs`, provided at least one speech chunk was seen. It then stays quiet until speech resumes,
/// which re-arms it. Pure value type: no clocks, no audio.
public struct PauseDetector: Sendable, Equatable {
    public let hangoverMs: Int
    private var heardSpeech = false
    private var silenceMs = 0
    private var fired = false

    public init(hangoverMs: Int = 250) {
        self.hangoverMs = hangoverMs
    }

    /// - Parameters:
    ///   - isSpeech: whether this chunk contains speech (for example `SileroVAD` probability ≥ a threshold).
    ///   - chunkMs: the chunk's duration in milliseconds.
    /// - Returns: `true` on the chunk where the pause is detected, otherwise `false`.
    public mutating func feed(isSpeech: Bool, chunkMs: Int) -> Bool {
        if isSpeech {
            heardSpeech = true
            silenceMs = 0
            fired = false
            return false
        }
        guard heardSpeech, !fired else { return false }
        silenceMs += max(0, chunkMs)
        guard silenceMs >= hangoverMs else { return false }
        fired = true
        return true
    }

    /// Forgets all history, as if newly created.
    public mutating func reset() {
        self = PauseDetector(hangoverMs: hangoverMs)
    }
}
