// Continuous listening in tests: a listener fed by hand, transcripts chosen per sentence, an addressee
// judge with scripted verdicts. No microphone, no model, nothing downloaded.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

/// A continuous listener the test feeds: `hear(i)` delivers sentence `i` (a one-sample segment whose value
/// is `i`). Records every call in order; `prepare()` (the download) is counted, never needed. Start while
/// speaking: `sayPartial` opens a segment id and yields a partial for it; `hear` closes the open one.
final class FakeListener: ContinuousListening, MicrophoneSharing, SilenceTelling, SpeechTelling, SpeechPreparing, PartialTranscriberSetting, @unchecked Sendable {
    enum Call: Equatable, Sendable {
        case start, stop, mute(Bool), pushToTalk(Bool)
        /// Not a listener call: the speaker's, logged here to order speech against muting.
        case spoke(String)
    }

    /// The start-while-speaking calls, in their own log (the older tests compare `calls` whole).
    enum PartialCall: Equatable, Sendable {
        /// `setPartialTranscriber`: on (a transcriber) or off (nil).
        case transcriber(Bool)
        case closeEarly(Int)
        /// The same, only `.likely`.
        case closeLikely(Int)
        case expectMore(Int)
    }

    private struct State {
        var calls: [Call] = []
        var partialCalls: [PartialCall] = []
        var started = false
        var prepares = 0
        var stream: AsyncStream<SpeechSegment>
        var continuation: AsyncStream<SpeechSegment>.Continuation
        var partials: AsyncStream<SpeechPartial>
        var partialContinuation: AsyncStream<SpeechPartial>.Continuation
        var openSegment: Int?
        var sounds: [SoundTarget] = []
        var heardSound: (@Sendable (String) -> Void)?
        var tellSilence: (@Sendable () -> Void)?
        var tellSpeech: (@Sendable () -> Void)?
    }

    private let state: Locked<State>
    /// What `start()` throws, while it is there.
    let startError = Locked<(any Error)?>(nil)
    /// Called with every call as it happens.
    let onCall = Locked<(@Sendable (Call) -> Void)?>(nil)

    init(startError: (any Error)? = nil) {
        let (stream, continuation) = AsyncStream.makeStream(of: SpeechSegment.self, bufferingPolicy: .unbounded)
        let (partials, partialContinuation) = AsyncStream.makeStream(of: SpeechPartial.self, bufferingPolicy: .unbounded)
        state = Locked(State(
            stream: stream, continuation: continuation, partials: partials, partialContinuation: partialContinuation
        ))
        self.startError.withLock { $0 = startError }
    }

    var calls: [Call] { state.current.calls }
    var partialCalls: [PartialCall] { state.current.partialCalls }
    var partials: AsyncStream<SpeechPartial> { state.current.partials }
    var openSegmentID: Int? { state.current.openSegment }

    func closeSegmentEarly(_ segmentID: Int) async {
        await closeSegmentEarly(segmentID, confidence: .certain)
    }

    func closeSegmentEarly(_ segmentID: Int, confidence: EarlyCloseConfidence) async {
        state.withLock { $0.partialCalls.append(confidence == .certain ? .closeEarly(segmentID) : .closeLikely(segmentID)) }
    }

    func expectMore(in segmentID: Int) async {
        state.withLock { $0.partialCalls.append(.expectMore(segmentID)) }
    }

    func setPartialTranscriber(_ transcriber: (any SpeechTranscribing)?) {
        state.withLock { $0.partialCalls.append(.transcriber(transcriber != nil)) }
    }

    /// While started: segment `segmentID` is open (or `open`, to make the partial stale) and this partial of
    /// it arrives.
    func sayPartial(
        _ text: String, segment segmentID: Int, stable: Bool = false, covers: Bool = false, audioMs: Int = 800, open: Int? = nil
    ) {
        let opens = state.withLock { state -> (@Sendable () -> Void)? in
            guard state.started else { return nil }
            let before = state.openSegment
            state.openSegment = open ?? segmentID
            state.partialContinuation.yield(SpeechPartial(
                segmentID: segmentID, text: text, audioMs: audioMs, isStable: stable, coversSpeech: covers
            ))
            return before == state.openSegment ? nil : state.tellSpeech
        }
        opens?()
    }

    /// Segment `segmentID`, which showed a partial, was dropped without a final (too short): Speech's one last
    /// partial for it, empty and `discarded`; no segment is open.
    func discardPartial(segment segmentID: Int, audioMs: Int = 800) {
        state.withLock { state in
            guard state.started else { return }
            state.openSegment = nil
            state.partialContinuation.yield(
                SpeechPartial(segmentID: segmentID, text: "", audioMs: audioMs, isStable: true, discarded: true)
            )
        }
    }

    /// The open segment ended without a sentence (muted, too short): no segment is open.
    func closeOpenSegment() {
        state.withLock { $0.openSegment = nil }
    }
    /// The sounds asked for now, by name.
    var soundsAskedFor: [String] { state.current.sounds.map(\.name) }

    func listen(for sounds: [SoundTarget], heard: @escaping @Sendable (String) -> Void) async -> Bool {
        state.withLock { ($0.sounds, $0.heardSound) = (sounds, heard) }
        return true
    }

    func tellSilence(_ told: @escaping @Sendable () -> Void) {
        state.withLock { $0.tellSilence = told }
    }

    func tellSpeech(_ told: @escaping @Sendable () -> Void) {
        state.withLock { $0.tellSpeech = told }
    }

    /// The capture has given nothing but zeros.
    func isSilent() { state.current.tellSilence?() }

    /// This sound is in the room: reported as Speech does, only if it was asked for and the microphone is on.
    func sound(_ name: String) {
        let heard = state.withLock { $0.started && $0.sounds.contains { $0.name == name } ? $0.heardSound : nil }
        heard?(name)
    }

    var isStarted: Bool { state.current.started }
    var prepareCount: Int { state.current.prepares }

    var segments: AsyncStream<SpeechSegment> { state.current.stream }

    func start() async throws {
        note(.start)
        if let error = startError.current { throw error }
        state.withLock { $0.started = true }
    }

    func stop() async {
        note(.stop)
        finishSession()
    }

    func setMuted(_ muted: Bool) async {
        note(.mute(muted))
    }

    func setPushToTalkActive(_ active: Bool) async {
        note(.pushToTalk(active))
    }

    var isPrepared: Bool { true }

    func prepare() async throws {
        state.withLock { $0.prepares += 1 }
    }

    /// Sentence `index`, while started (the open segment, if any, is the one that ends), read already when it has a `transcript`.
    func hear(_ index: Int, transcript: String? = nil, closingSilence: TimeInterval = 0) {
        state.withLock { state in
            guard state.started else { return }
            state.openSegment = nil
            state.continuation.yield(SpeechSegment(samples: [Float(index)], transcript: transcript, closingSilence: closingSilence))
        }
    }

    /// A recording, while started; `ListeningScript` reads it as push-to-talk audio.
    func hear(samples: [Float]) {
        state.withLock { state in
            guard state.started else { return }
            state.openSegment = nil
            state.continuation.yield(SpeechSegment(samples: samples))
        }
    }

    /// The capture ended without `stop()` (microphone unplugged).
    func endOnItsOwn() {
        finishSession()
    }

    func note(_ call: Call) {
        state.withLock { $0.calls.append(call) }
        onCall.current?(call)
    }

    private func finishSession() {
        let continuation = state.withLock { state -> AsyncStream<SpeechSegment>.Continuation? in
            guard state.started else { return nil }
            state.started = false
            state.openSegment = nil
            let old = state.continuation
            (state.stream, state.continuation) = AsyncStream.makeStream(of: SpeechSegment.self, bufferingPolicy: .unbounded)
            state.partialContinuation.finish()
            (state.partials, state.partialContinuation) = AsyncStream.makeStream(of: SpeechPartial.self, bufferingPolicy: .unbounded)
            return old
        }
        continuation?.finish()
    }
}

/// The system's word that the microphone may be back (wake, unlock, another input device), given by hand.
/// The same for the screen (`SessionDependencies.screenMayHaveChanged`).
typealias ScreenHints = MicrophoneHints

final class MicrophoneHints: Sendable {
    private let readers = Locked<(next: Int, all: [Int: AsyncStream<Void>.Continuation])>((0, [:]))

    /// How many are waiting for a word: none once nobody tries to take the microphone back.
    var readerCount: Int { readers.current.all.count }

    func stream() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let id = readers.withLock { readers -> Int in
            readers.next += 1
            readers.all[readers.next] = continuation
            return readers.next
        }
        continuation.onTermination = { [weak self] _ in self?.readers.withLock { _ = $0.all.removeValue(forKey: id) } }
        return stream
    }

    func send() { readers.current.all.values.forEach { $0.yield() } }
}

/// Transcripts by sentence index; push-to-talk audio (any other samples) reads `pushToTalkText`. Records
/// the order sentences were transcribed in and how many were transcribed at once.
final class ListeningScript: @unchecked Sendable {
    private let texts: [String]
    private let holds: [Int: Latch]
    private let pushToTalkText: String
    private let state = Locked((order: [Int](), active: 0, maxActive: 0))
    /// Awaited before a sentence's text is given: with voices, until the session knows whose it is.
    let beforeText = Locked<(@Sendable (Int) async -> Void)?>(nil)

    init(_ texts: [String], holds: [Int: Latch] = [:], pushToTalkText: String = "scorri giù") {
        self.texts = texts
        self.holds = holds
        self.pushToTalkText = pushToTalkText
    }

    var order: [Int] { state.current.order }
    var maxActive: Int { state.current.maxActive }

    func transcribe(_ samples: [Float]) async -> String {
        guard samples.count == 1, let first = samples.first, first >= 0, first == first.rounded() else {
            return pushToTalkText
        }
        let index = Int(first)
        state.withLock {
            $0.order.append(index)
            $0.active += 1
            $0.maxActive = max($0.maxActive, $0.active)
        }
        if let hold = holds[index] { await hold.wait() }
        await beforeText.current?(index)
        state.withLock { $0.active -= 1 }
        return index < texts.count ? texts[index] : ""
    }
}

/// An addressee judge with scripted verdicts (the last repeats); each call may spend `usd` into `meter`,
/// as the live judge's metered client does.
final class FakeJudge: AddresseeJudging, @unchecked Sendable {
    struct Call: Equatable {
        let transcript: String
        let recentTurns: String?
        var peopleTalking = false
        var speaker: SpeakerFact?
    }

    private let verdicts: [AddresseeVerdict]
    private let meter: CostMeter?
    private let usd: Double
    private let hold: Latch?
    private let received = Locked<[Call]>([])

    /// `hold`: every call waits for it before answering.
    init(_ verdicts: [AddresseeVerdict], meter: CostMeter? = nil, usd: Double = 0, hold: Latch? = nil) {
        self.verdicts = verdicts
        self.meter = meter
        self.usd = usd
        self.hold = hold
    }

    var calls: [Call] { received.current }

    /// The Kit always says whether people are talking.
    func judge(transcript: String, recentTurns: String?) async -> AddresseeJudgement {
        Issue.record("The judge was asked without saying whether people are talking")
        return await judge(transcript: transcript, recentTurns: recentTurns, peopleTalking: false)
    }

    func judge(transcript: String, recentTurns: String?, peopleTalking: Bool) async -> AddresseeJudgement {
        await judge(transcript: transcript, recentTurns: recentTurns, peopleTalking: peopleTalking, speaker: nil)
    }

    func judge(transcript: String, recentTurns: String?, peopleTalking: Bool, speaker: SpeakerFact?) async -> AddresseeJudgement {
        let index = received.withLock { list -> Int in
            list.append(Call(transcript: transcript, recentTurns: recentTurns, peopleTalking: peopleTalking, speaker: speaker))
            return list.count - 1
        }
        if let hold { await hold.wait() }
        if let meter, usd > 0 { meter.record(sonnetSpend(usd: usd)) }
        return AddresseeJudgement(verdict: verdicts[min(index, verdicts.count - 1)], usage: nil)
    }
}

/// A scripted `ConversationResponder`: call k plays script k (the last one repeats). It asks nothing of a model.
final class FakeResponder: ConversationResponding, @unchecked Sendable {
    enum Step: Sendable {
        case text(String)
        case needsMac
        /// Waits for the latch (or for the reader to go away) before the next step.
        case hold(Latch)
        case fail(ConversationReplyError)
        case spend(CostMeter, usd: Double)
    }

    struct Call: Equatable {
        let utterance: String
        let context: ConversationReplyContext
    }

    private let scripts: [[Step]]
    private let received = Locked<[Call]>([])
    private let cancelledCount = Locked(0)

    init(_ scripts: [Step]...) { self.scripts = scripts }

    var calls: [Call] { received.current }
    /// How many replies were cut by their reader.
    var cancelled: Int { cancelledCount.current }

    func reply(to utterance: String, context: ConversationReplyContext) -> AsyncThrowingStream<ConversationReplyEvent, Error> {
        let index = received.withLock { list -> Int in
            list.append(Call(utterance: utterance, context: context))
            return list.count - 1
        }
        let steps = scripts[min(index, scripts.count - 1)]
        let cancelledCount = self.cancelledCount
        return AsyncThrowingStream { continuation in
            let task = Task {
                for step in steps {
                    switch step {
                    case .text(let piece): continuation.yield(.text(piece))
                    case .needsMac: continuation.yield(.needsMac)
                    case .hold(let latch): await latch.wait()
                    case .fail(let error): return continuation.finish(throwing: error)
                    case .spend(let meter, let usd): meter.record(sonnetSpend(usd: usd))
                    }
                    if Task.isCancelled { return }
                }
                continuation.yield(.finished)
                continuation.finish()
            }
            continuation.onTermination = { reason in
                if case .cancelled = reason {
                    cancelledCount.withLock { $0 += 1 }
                    task.cancel()
                }
            }
        }
    }
}

extension EventLog {
    /// Every `.aside`, in order.
    var asides: [(text: String, done: Bool)] {
        all.compactMap { event in
            if case .aside(let text, let done) = event { return (text, done) }
            return nil
        }
    }

    /// Every `.replyPartial`, in order.
    var liveReplies: [String] {
        all.compactMap { event in
            if case .replyPartial(let text) = event { return text }
            return nil
        }
    }
}

extension EventLog {
    var ignoredSpeech: [String] {
        all.compactMap { event in
            if case .ignoredSpeech(let text) = event { return text }
            return nil
        }
    }

    var listeningStatuses: [ContinuousListeningStatus] {
        all.compactMap { event in
            if case .continuousListening(let status) = event { return status }
            return nil
        }
    }
}

extension Harness {
    /// The microphone is lost and the next slow try is counted from now: it comes when the clock moves by `listeningSlowRetryMs`.
    func waitsToTryAgain() async -> Bool {
        await eventually { session.shared.withLock { $0.openMic.triesAgainSince } == session.timing.now() }
    }
}

/// A session with a fake listener; listening is switched on unless `switchOn` is false.
struct ListeningRig {
    let harness: Harness
    let listener: FakeListener
    let script: ListeningScript

    var session: Session { harness.session }
    var events: EventLog { harness.events }

    static func make(
        _ texts: [String], holds: [Int: Latch] = [:], judge: (any AddresseeJudging)? = nil, mode: ExecutionMode = .dryRun,
        reader: FakeReader = FakeReader(Sample.snapshot()), executor: (any ActionLineStreaming)? = nil,
        actor: FakeActor = FakeActor(), confirm: Bool = false, escalation: (any SessionEscalationHandling)? = nil, costMeter: CostMeter = CostMeter(),
        clock: Locked<Date> = Locked(Date(timeIntervalSince1970: 1_000_000)), holdConfirmation: Bool = false,
        monthlyLedger: MonthlyLedger? = nil, monthlyCapUSD: Double? = nil, pushToTalkText: String = "scorri giù",
        listener: FakeListener = FakeListener(), switchOn: Bool = true, spokenReplies: Bool = true,
        capturer: FakeCapturer = FakeCapturer(), limits: RunLimits = RunLimits(), quickReaction: Bool = true,
        settler: FakeSettler = FakeSettler(), screen: FakeScreen? = nil, heldSleeps: HeldSleeps? = nil,
        responder: (any ConversationResponding)? = nil, secureInput: SecureInputProbe = SecureInputProbe { false },
        drafter: (any BoardDrafting)? = nil, plannerObservations: Bool = false, frontWindow: (any FrontWindowLocating)? = nil, voices: (any SpeakerIdentifying)? = nil,
        openApps: [OpenApp]? = nil, watchesScreen: Bool = false, screenIsOn: (@Sendable () -> Bool)? = nil, screenIsLocked: (@Sendable () -> Bool)? = nil,
        hints: MicrophoneHints? = nil, wiring: (@Sendable (inout SessionDependencies) -> Void)? = nil, onSleep: (@Sendable (Int) async -> Void)? = nil,
        tuning: (@Sendable (inout SessionTiming) -> Void)? = nil
    ) async throws -> ListeningRig {
        let script = ListeningScript(texts, holds: holds, pushToTalkText: pushToTalkText)
        let harness = Harness(
            mode: mode, reader: reader, actor: actor, executor: executor, confirm: confirm,
            transcriber: FakeTranscriber(script: { await script.transcribe($0) }), limits: limits, escalation: escalation,
            costMeter: costMeter, clock: clock, capturer: capturer,
            holdConfirmation: holdConfirmation, monthlyLedger: monthlyLedger, monthlyCapUSD: monthlyCapUSD, secureInput: secureInput,
            continuousListener: listener, addresseeJudge: judge, spokenReplies: spokenReplies, plannerObservations: plannerObservations,
            settlerOverride: settler, screen: screen, quickReaction: quickReaction, heldSleeps: heldSleeps, responder: responder, drafter: drafter,
            frontWindow: frontWindow, openApps: openApps, speakerIdentifier: voices, watchesScreen: watchesScreen, screenIsOn: screenIsOn, screenIsLocked: screenIsLocked,
            hints: hints, wiring: wiring, onSleep: onSleep, tuning: tuning
        )
        if let voices = voices as? FakeVoices {
            // The voice is known before the text, unless the test holds it.
            let session = harness.session
            script.beforeText.withLock {
                $0 = { [weak session] index in
                    guard voices.holds[index] == nil else { return }
                    _ = await eventually { session?.shared.withLock { $0.openMic.current?.speaker.isKnown } ?? true }
                }
            }
        }
        try harness.session.start()
        _ = await eventually { harness.session.voiceStatus == .ready }
        if switchOn { try await harness.session.setContinuousListening(true) }
        return ListeningRig(harness: harness, listener: listener, script: script)
    }

    /// Sentence `index` is heard; waits until it has been transcribed and the open microphone is idle again
    /// (nothing waiting or being judged). A turn it started may still be running.
    func hear(_ index: Int) async {
        listener.hear(index)
        _ = await eventually { script.order.contains(index) }
        _ = await eventually {
            harness.session.shared.withLock { !$0.openMic.processing && $0.openMic.backlog.isEmpty }
        }
    }

    func waitsToTryAgain() async -> Bool { await harness.waitsToTryAgain() }

    /// Hears `index` and waits for one more turn to finish.
    func hearTurn(_ index: Int) async -> Bool {
        let before = events.records.count
        listener.hear(index)
        return await events.waitForTurns(before + 1)
    }

    /// Hears `index` and waits for one more ignored sentence.
    func hearIgnored(_ index: Int) async -> Bool {
        let before = events.ignoredSpeech.count
        listener.hear(index)
        return await events.waitUntil { _ in events.ignoredSpeech.count > before }
    }
}
