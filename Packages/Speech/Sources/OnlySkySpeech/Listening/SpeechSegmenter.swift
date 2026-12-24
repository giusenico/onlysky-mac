/// Cuts a stream of VAD frames into spoken sentences. Pure value type: no clocks, no audio devices, no model.
///
/// - A frame is speech when its probability reaches `speechThreshold`; once speaking, frames stay speech
///   down to `silenceThreshold` (Silero-style hysteresis).
/// - A sentence starts at its first speech frame and carries the `preRollSamples` heard just before it.
/// - It ends when `PauseDetector` reports `pauseMs` of non-speech. The segment keeps
///   `trailingPaddingSamples` after the last speech frame; the rest of the pause is not sent.
/// - Sentences whose voiced span (first to last speech frame) is shorter than `minimumSpeechSamples` are
///   dropped as blips.
/// - A sentence reaching `maximumSegmentSamples` is cut there and emitted; the remainder continues as a new
///   segment, which is kept even if short, as long as it holds speech.
/// - Every open sentence (and every continuation after a cut) gets a new id, counted from `nextSegmentID`.
/// - Early close: `requestEarlyClose(of:confidence:at:)` ends the open sentence as soon as it ends in
///   `earlyCloseSilenceSamples` of non-speech (`likelyCloseSilenceSamples` for a likely one; whole frames)
///   instead of the full pause. A speech frame that starts at or after the request withdraws it; a frame
///   already under way when it came does not. A certain and a likely request stand side by side: the first
///   one confirmed closes.
struct SpeechSegmenter {
    struct Parameters: Sendable, Equatable {
        var sampleRate: Double
        var frameSamples: Int
        var preRollSamples: Int
        var pauseMs: Int
        var minimumSpeechSamples: Int
        var maximumSegmentSamples: Int
        var trailingPaddingSamples: Int
        var speechThreshold: Float
        var silenceThreshold: Float
        /// Trailing non-speech that confirms a certain early close.
        var earlyCloseSilenceSamples: Int
        /// The same for a likely one.
        var likelyCloseSilenceSamples: Int

        var frameMs: Int { Int((Double(frameSamples) * 1_000 / sampleRate).rounded()) }

        func silenceSamples(confirming confidence: EarlyCloseConfidence) -> Int {
            switch confidence {
            case .certain: earlyCloseSilenceSamples
            case .likely: likelyCloseSilenceSamples
            }
        }
    }

    /// A sentence that ended: its id, and its segment, or `nil` when it was dropped as too short.
    struct Ended: Equatable {
        let id: Int
        let segment: SpeechSegment?
        /// `SpeechSegmenter.speechFrames` when it ended.
        let speechFrames: Int
        /// Not cut at the maximum length, nor the rest of a sentence that was.
        let isWhole: Bool
    }

    private struct Sentence {
        var samples: [Float]
        /// Index of the first speech sample (after the pre-roll).
        var speechStart: Int
        /// Index just past the last speech frame.
        var lastSpeechEnd: Int
        /// The tail of a sentence cut at the maximum length.
        var isContinuation: Bool

        /// Samples of non-speech at its end.
        var silence: Int { samples.count - lastSpeechEnd }
    }

    let parameters: Parameters
    /// Recent audio while no sentence is open, at most `preRollSamples`.
    private var history: [Float] = []
    private var sentence: Sentence?
    private var voiced = false
    private var pause: PauseDetector
    /// Positions (in samples fed) of the early-close requests for the open sentence.
    private var earlyCloseFrom: [EarlyCloseConfidence: Int] = [:]

    /// Id of the open sentence, `nil` between sentences.
    private(set) var openSegmentID: Int?
    /// The id the next sentence will get.
    private(set) var nextSegmentID: Int
    /// Samples fed so far: the position, in this segmenter's own count, of the next frame.
    private(set) var fedSamples = 0
    /// Speech frames fed so far: while it stays the same, no speech has come.
    private(set) var speechFrames = 0

    init(_ parameters: Parameters, nextSegmentID: Int = 1) {
        self.parameters = parameters
        self.nextSegmentID = nextSegmentID
        pause = PauseDetector(hangoverMs: parameters.pauseMs)
    }

    var isInSpeech: Bool { sentence != nil }

    /// The open sentence's audio so far, pre-roll included (empty between sentences).
    var openSamples: [Float] { sentence?.samples ?? [] }

    /// Samples of the open sentence from its first speech frame on (0 between sentences).
    var openSpeechSamples: Int { sentence.map { $0.samples.count - $0.speechStart } ?? 0 }

    /// The open sentence's last frame was not speech.
    var isPausing: Bool { sentence.map { $0.silence > 0 } ?? false }

    /// `true` once the open sentence would be kept if it ended now: its voiced span has reached
    /// `minimumSpeechSamples` (any voiced audio for a continuation). The voiced span only grows, so this
    /// stays `true` until the sentence ends.
    var openIsLongEnough: Bool { sentence.map(isLongEnough) ?? false }

    private func isLongEnough(_ sentence: Sentence) -> Bool {
        let voicedSpan = sentence.lastSpeechEnd - sentence.speechStart
        return sentence.isContinuation ? voicedSpan > 0 : voicedSpan >= parameters.minimumSpeechSamples
    }

    /// Asks to end sentence `id` once it ends in the silence that confirms `confidence`. `position` is
    /// where the request falls in the samples fed (it may lie ahead of `fedSamples`, inside audio not yet
    /// framed). If the sentence already ends in that much silence it closes now and is returned (kept or
    /// dropped). `nil`: armed, or ignored because `id` is not the open sentence.
    mutating func requestEarlyClose(of id: Int, confidence: EarlyCloseConfidence, at position: Int) -> Ended? {
        guard let open = sentence, openSegmentID == id else { return nil }
        if open.silence >= parameters.silenceSamples(confirming: confidence) { return closeSentence() }
        earlyCloseFrom[confidence] = position
        return nil
    }

    /// Feeds one frame (`frameSamples` samples) with its speech probability; returns the sentences it ends.
    mutating func feed(_ frame: [Float], probability: Float) -> [Ended] {
        let isSpeech = probability >= (voiced ? parameters.silenceThreshold : parameters.speechThreshold)
        voiced = isSpeech
        if isSpeech { speechFrames += 1 }
        let frameStart = fedSamples
        fedSamples += frame.count
        var completed: [Ended] = []

        if var open = sentence {
            open.samples.append(contentsOf: frame)
            if isSpeech {
                open.lastSpeechEnd = open.samples.count
                // The owner went on talking after a request: it lapses and the sentence stays open.
                earlyCloseFrom = earlyCloseFrom.filter { frameStart < $0.value }
            }
            sentence = open
            let paused = pause.feed(isSpeech: isSpeech, chunkMs: parameters.frameMs)
            let confirmed = earlyCloseFrom.keys.contains { open.silence >= parameters.silenceSamples(confirming: $0) }
            if paused || confirmed {
                if let ended = closeSentence() { completed.append(ended) }
                return completed
            }
        } else if isSpeech {
            let preRoll = Array(history.suffix(parameters.preRollSamples))
            sentence = Sentence(
                samples: preRoll + frame, speechStart: preRoll.count,
                lastSpeechEnd: preRoll.count + frame.count, isContinuation: false)
            openNewID()
            history = []
            pause.reset()
            _ = pause.feed(isSpeech: true, chunkMs: parameters.frameMs)
        } else {
            remember(frame)
            return completed
        }

        while var open = sentence, open.samples.count >= parameters.maximumSegmentSamples {
            let limit = parameters.maximumSegmentSamples
            let cut = SpeechSegment(samples: Array(open.samples.prefix(limit)), sampleRate: parameters.sampleRate)
            if let id = openSegmentID {
                completed.append(Ended(id: id, segment: cut, speechFrames: speechFrames, isWhole: false))
            }
            open.samples.removeFirst(limit)
            open.speechStart = 0
            open.lastSpeechEnd = max(0, open.lastSpeechEnd - limit)
            open.isContinuation = true
            sentence = open
            openNewID()
        }
        return completed
    }

    /// The open sentence (new, or the continuation after a cut) gets the next id; any early-close requests
    /// belonged to the previous one.
    private mutating func openNewID() {
        openSegmentID = nextSegmentID
        nextSegmentID += 1
        earlyCloseFrom = [:]
    }

    private mutating func closeSentence() -> Ended? {
        guard let closed = sentence, let id = openSegmentID else { return nil }
        sentence = nil
        openSegmentID = nil
        earlyCloseFrom = [:]
        pause.reset()
        history = []
        // Only the silence after its last word: what comes next must not begin with the end of this one.
        remember(Array(closed.samples.dropFirst(closed.lastSpeechEnd)))
        var segment: SpeechSegment?
        if isLongEnough(closed) {
            let end = min(closed.samples.count, closed.lastSpeechEnd + parameters.trailingPaddingSamples)
            segment = SpeechSegment(
                samples: Array(closed.samples[..<end]), sampleRate: parameters.sampleRate,
                closingSilence: Double(closed.silence) / parameters.sampleRate)
        }
        return Ended(id: id, segment: segment, speechFrames: speechFrames, isWhole: !closed.isContinuation)
    }

    private mutating func remember(_ samples: [Float]) {
        history.append(contentsOf: samples.suffix(parameters.preRollSamples))
        if history.count > parameters.preRollSamples {
            history.removeFirst(history.count - parameters.preRollSamples)
        }
    }
}
