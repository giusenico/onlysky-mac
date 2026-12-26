/// Cuts a stream of VAD frames into spoken sentences. Pure value type: no clocks, no audio devices, no model.
///
/// - A frame is speech when its probability reaches `speechThreshold`; once speaking, frames stay speech
///   down to `silenceThreshold` (Silero-style hysteresis).
/// - A sentence starts at its first speech frame and carries the `preRollSamples` heard just before it.
/// - It ends after `pauseMs` of non-speech. The segment keeps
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
/// - A longer pause: after `expectMore(in:)` the silence going on closes the sentence only after `unfinishedPauseMs`, until it is heard
///   to go on. An early close is not held back by it.
/// - A second row of frames may be judged half a frame after the first (`feedBetween`). It only says how long the open sentence has been
///   silent: a silence that began in the middle of a frame is counted from there, and ends sooner. Where sentences begin, what they
///   hold and how long their speech lasted is up to the first row alone.
struct SpeechSegmenter {
    struct Parameters: Sendable, Equatable {
        var sampleRate: Double
        var frameSamples: Int
        var preRollSamples: Int
        var pauseMs: Int
        /// The pause after a sentence that cannot be over.
        var unfinishedPauseMs: Int
        var minimumSpeechSamples: Int
        var maximumSegmentSamples: Int
        var trailingPaddingSamples: Int
        var speechThreshold: Float
        var silenceThreshold: Float
        /// Trailing non-speech that confirms a certain early close.
        var earlyCloseSilenceSamples: Int
        /// The same for a likely one.
        var likelyCloseSilenceSamples: Int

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
    }

    let parameters: Parameters
    /// Recent audio while no sentence is open, at most `preRollSamples`.
    private var history: [Float] = []
    private var sentence: Sentence?
    private var voiced = false
    /// The same for the second row.
    private var voicedBetween = false
    /// Where the silence going on began (in samples fed), as the frames of the first row have it, and as both rows do.
    private var silentSince: Int?
    private var quietSince: Int?
    /// The end of the last frame judged, of either row.
    private var heardUntil = 0
    /// The second row heard speech after the first's last frame.
    private var resumed = false
    /// Audio the second row found silent and the first has not judged yet.
    private var quietAhead: [Float] = []
    /// Positions (in samples fed) of the early-close requests for the open sentence.
    private var earlyCloseFrom: [EarlyCloseConfidence: Int] = [:]
    /// The open sentence, as far as it was heard before the silence going on, cannot be over.
    private var expectsMore = false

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
    }

    var isInSpeech: Bool { sentence != nil }

    /// The open sentence's audio so far, pre-roll included (empty between sentences).
    var openSamples: [Float] { sentence?.samples ?? [] }

    /// The same with what the second row has already found silent.
    var openSamplesJudged: [Float] { sentence.map { $0.samples + quietAhead } ?? [] }

    /// Samples of the open sentence from its first speech frame on (0 between sentences).
    var openSpeechSamples: Int { sentence.map { $0.samples.count - $0.speechStart } ?? 0 }

    /// The open sentence's last frame was not speech.
    var isPausing: Bool { sentence != nil && quietSince != nil }

    /// Samples of non-speech at the end of the open sentence; none while the second row hears it going on.
    private var silence: Int { resumed ? 0 : quietSince.map { heardUntil - $0 } ?? 0 }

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
        guard sentence != nil, openSegmentID == id else { return nil }
        if silence >= parameters.silenceSamples(confirming: confidence) { return closeSentence() }
        earlyCloseFrom[confidence] = position
        return nil
    }

    /// The silence sentence `id` ends in now is waited for longer. Ignored if `id` is not the open sentence, or is being spoken again: what was
    /// asked was about the words before.
    mutating func expectMore(in id: Int) {
        if openSegmentID == id, silence > 0 { expectsMore = true }
    }

    /// Feeds one frame (`frameSamples` samples) with its speech probability; returns the sentences it ends.
    mutating func feed(_ frame: [Float], probability: Float) -> [Ended] {
        let isSpeech = probability >= (voiced ? parameters.silenceThreshold : parameters.speechThreshold)
        voiced = isSpeech
        if isSpeech { speechFrames += 1 }
        let frameStart = fedSamples
        fedSamples += frame.count
        heardUntil = fedSamples
        resumed = false
        quietAhead = []
        silentSince = isSpeech ? nil : silentSince ?? frameStart
        quietSince = isSpeech ? nil : quietSince ?? frameStart
        var completed: [Ended] = []

        if var open = sentence {
            open.samples.append(contentsOf: frame)
            if isSpeech {
                open.lastSpeechEnd = open.samples.count
                expectsMore = false
                // The owner went on talking after a request: it lapses and the sentence stays open.
                earlyCloseFrom = earlyCloseFrom.filter { frameStart < $0.value }
            }
            sentence = open
            if silenceIsEnough {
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
            voicedBetween = true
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

    /// Judges a frame of the second row: the last half of the last frame fed and `ahead`, the first half of the next one. Returns the
    /// sentence it ends.
    mutating func feedBetween(ahead: [Float], probability: Float) -> Ended? {
        let isSpeech = probability >= (voicedBetween ? parameters.silenceThreshold : parameters.speechThreshold)
        voicedBetween = isSpeech
        let start = fedSamples + ahead.count - parameters.frameSamples
        resumed = isSpeech
        guard sentence != nil else { return nil }
        if isSpeech {
            // Of the silence only what the first row has heard itself is left, if its next frame goes on with it.
            quietSince = silentSince
            return nil
        }
        quietSince = quietSince ?? start
        heardUntil = fedSamples + ahead.count
        quietAhead = ahead
        return silenceIsEnough ? closeSentence() : nil
    }

    /// The silence has lasted a whole pause, or as long as an early close asked for.
    private var silenceIsEnough: Bool {
        guard silence > 0 else { return false }
        return Double(silence) * 1_000 / parameters.sampleRate >= Double(expectsMore ? parameters.unfinishedPauseMs : parameters.pauseMs)
            || earlyCloseFrom.keys.contains { silence >= parameters.silenceSamples(confirming: $0) }
    }

    /// The open sentence (new, or the continuation after a cut) gets the next id; any early-close requests
    /// belonged to the previous one.
    private mutating func openNewID() {
        openSegmentID = nextSegmentID
        nextSegmentID += 1
        earlyCloseFrom = [:]
        expectsMore = false
    }

    private mutating func closeSentence() -> Ended? {
        guard let closed = sentence, let id = openSegmentID else { return nil }
        let silence = silence
        sentence = nil
        openSegmentID = nil
        earlyCloseFrom = [:]
        expectsMore = false
        quietAhead = []
        history = []
        // Only the silence after its last word: what comes next must not begin with the end of this one.
        remember(Array(closed.samples.dropFirst(closed.lastSpeechEnd)))
        var segment: SpeechSegment?
        if isLongEnough(closed) {
            let end = min(closed.samples.count, closed.lastSpeechEnd + parameters.trailingPaddingSamples)
            segment = SpeechSegment(
                samples: Array(closed.samples[..<end]), sampleRate: parameters.sampleRate,
                closingSilence: Double(silence) / parameters.sampleRate)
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
