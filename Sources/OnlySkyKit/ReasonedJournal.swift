// OnlySkyKit — the journal with the reasons of the outcomes, why and how long the turn waited and how it ended. `TurnRecord` (Core) has no field for them, so Kit writes
// the same JSON line `JSONLJournal` writes, plus:
// - `outcomeReasons`: one string per entry of `outcomes`, "" where there is none;
// - `actionMs`: one whole number per entry of `actions`, the milliseconds from the end of speech (0 in `marks`) to when its outcome
//   was recorded, skipped and denied ones too, so that a long run shows where its time went; absent when there were no actions;
// - `confirmations`: one entry per entry of `actions`, null where no confirmation was asked
//   (`JournalConfirmation`: the gate's reason code, the reason in words, the wait, the result);
// - `confirmationWaitMs`: the turn's total time in confirmation panels, also in `marks.confirmationWait`
//   (a panel answered before the first action delays `marks.executed` by its wait);
// - `reply`: the turn's last reply shown to the owner (at most 300 characters), absent when there was none;
// - `ended`: how a planner run ended (`PlannerEnded`), or that the owner's words ended a turn of any route
//   (`changed`, `instruction`); absent otherwise;
// - `firstWordsMs`: from the end of speech to the first words of a reply on screen, absent when there were none;
// - `holds`, `holdMs`: how many times, and how long in all, the turn waited before an action while the owner spoke to
//   it (`SpeechHold`); `waitsCut`: the `wait`s their words ended early. Absent when none;
// - `speaker`: whose voice an open-microphone sentence was, `owner`, `other` or `unsure`, once the owner's voice was learned
//   (`Session+Speaker`); absent otherwise. With it, so that the bars can be set on real voices: `speakerScore` (how like the
//   learned voice it was, -1 to 1, 2 decimals), `speakerSeconds` (the speech in it, 1 decimal), each absent when not known, and
//   `speakerLate`: `true` when the answer was not there in time. Never more than the label and these numbers: no print;
// - `judgeMs`: how long the addressee judge took over an open-microphone sentence, absent when it was not asked;
// - `closingSilenceMs`: how long an open-microphone sentence had been silent when it was taken as over (in steps of 128 ms). The clocks of
//   `marks` start then, so its last word is this much earlier. Absent when it was cut while still being said;
// - `pureAnswer`: `true` when the planner only answered (a question or chat: it replied and performed no action),
//   absent otherwise;
// - `instructions`: what the owner said while the turn ran and the open microphone accepted as an instruction
//   (`JournalInstruction`: text, when, what became of it), absent when none. Ignored speech is never here;
// - `observationRejected`: the API's error text the one time it rejected the screen sent with a planner turn's
//   first request (later planner turns of the session send none), absent otherwise.
// - `requests`: the requests to the model that ended since the line before (`RequestReport`: model, sizes, times, tokens, how it ended), those
//   of sentences let go meanwhile included; absent when none. Numbers and names only, never a word sent or answered.
// - `task`: a background task (`JournalTask`), on the line of the turn that launched it (its `kind`: in a folder of its own or in one the owner
//   named) and on one of its own when it ends (route `background-end`, no utterance: how it ended, how many files it moved, new files and
//   folders); absent otherwise. No name of a file and nothing of what is in them.
// Talk (route `conversation`, `Session+Talk`) is a record like any other; written beside a running task it costs 0: its
// spend is in that task's record.
// Readers of `TurnRecord` (`bench journal`) ignore the extra keys; older lines lack them and load as before.
import Foundation
import OnlySkyCore
import OnlySkyModels

public protocol ReasonedJournalWriting: JournalWriting {
    /// `outcomeReasons`: one per `record.outcomes`, in order ("" where there is none).
    func append(_ record: TurnRecord, outcomeReasons: [String])
    /// The record with everything Kit knows about the turn beyond it. Default: only the reasons.
    func append(_ record: TurnRecord, details: JournalDetails)
}

extension ReasonedJournalWriting {
    public func append(_ record: TurnRecord, details: JournalDetails) {
        append(record, outcomeReasons: details.outcomeReasons)
    }
}

/// One confirmation asked during a turn (the approval panel, or the planner's own `request_confirmation`).
public struct JournalConfirmation: Codable, Equatable, Sendable {
    /// `approved`, `denied`, `timeout`, `changed-after-approval` (approved, then refused because what was
    /// approved changed: see `changedAt`), `cancelled` (the turn stopped while the panel was up),
    /// `dry-run` (it would have been asked).
    public enum Result: String, Codable, Sendable {
        case approved, denied, timeout, cancelled
        /// Withdrawn by a spoken correction (`Correction`): not approved.
        case corrected
        case changedAfterApproval = "changed-after-approval"
        case dryRun = "dry-run"
    }

    /// Core's `GateDecision.reasonCode` ("sensitive_word", "decider_risk"…), Kit's `unidentified_point`
    /// (a coordinate click on a point nothing identifies, strict profile or sensitive app), or
    /// `planner-requested` (the planner's `request_confirmation`).
    public var code: String
    /// The reason the owner saw, at most `OutcomeReason.maxMessageLength` (200) characters.
    public var reason: String
    /// How long the panel was up, in milliseconds (0 when nothing was shown).
    public var waitMs: Int
    public var result: Result
    /// With `changedAfterApproval`: `recheck` (Kit's re-check of the element after the panel), `gate` (the
    /// re-check asked another confirmation) or `platform` (the platform's own check at the click).
    public var changedAt: String?
    /// `planner-requested` when no panel was shown for this action because the planner's own confirmation,
    /// just approved, covered it.
    public var via: String?

    public init(code: String, reason: String, waitMs: Int, result: Result, changedAt: String? = nil, via: String? = nil) {
        self.code = code
        self.reason = reason
        self.waitMs = waitMs
        self.result = result
        self.changedAt = changedAt
        self.via = via
    }
}

/// One instruction the owner spoke while the turn ran (open microphone), accepted for the running task.
public struct JournalInstruction: Codable, Equatable, Sendable {
    /// `planner`: given to this turn's planner; `next-turn`: not taken by this turn, passed on as the next turn
    /// (the first one is its utterance); `discarded`: dropped when the owner stopped, paused or took over the turn,
    /// the kill switch, or a new command.
    public enum Delivery: String, Codable, Sendable {
        case planner
        case nextTurn = "next-turn"
        case discarded
    }

    /// The owner's words as accepted (at most `InstructionQueue.maxLength` characters).
    public var text: String
    /// When the sentence was heard.
    public var at: Date
    public var delivery: Delivery

    public init(text: String, at: Date, delivery: Delivery) {
        self.text = text
        self.at = at
        self.delivery = delivery
    }
}

/// What the journal keeps about a turn besides `TurnRecord`.
public struct JournalDetails: Equatable, Sendable {
    /// One per `record.outcomes` ("" where there is none).
    public var outcomeReasons: [String]
    /// One per `record.actions` (nil where no confirmation was asked).
    public var confirmations: [JournalConfirmation?]
    /// Total time confirmation panels were up during the turn, in milliseconds.
    public var confirmationWaitMs: Int
    /// The turn's last reply to the owner (at most `maxReplyLength` characters), nil when none.
    public var reply: String?
    /// How a planner run ended, or that the owner's words ended the turn (`PlannerEnded`); nil otherwise.
    public var ended: String?
    /// The planner only answered: it replied and performed no action (`PlannerReport.isPureAnswer`).
    public var pureAnswer: Bool
    /// Instructions the owner spoke while the turn ran, in order.
    public var instructions: [JournalInstruction]
    /// The API's error text when it rejected the screen sent with this turn's first planner request.
    public var observationRejected: String?
    /// The planner ran in guide mode («Guida», dry-run): it showed the owner how and never acted.
    public var guided: Bool
    /// Guide mode: how many marks (`point_at`) the run showed.
    public var pointsShown: Int
    /// Guide mode: total time spent waiting for the owner's steps, in milliseconds (not counted toward the
    /// turn's time limit).
    public var guidanceWaitMs: Int
    /// Continuous listening: the sentence was closed early, on a stable partial that was already a complete
    /// command (`Session+QuickReaction`).
    public var earlyClose: Bool
    /// Continuous listening with partials: milliseconds from when the last words of the sentence first appeared
    /// in a partial to routing (a lower bound of end of speech to routing); nil when it cannot be measured.
    public var speechToRouteMs: Int?
    /// How many times the turn waited before an action because the owner was speaking to it, and how long in all, in
    /// milliseconds (not counted toward the turn's time limit).
    public var holds: Int
    public var holdMs: Int
    /// How many `wait`s the owner's words ended early.
    public var waitsCut: Int
    /// Milliseconds from the end of speech to the first words of a reply on screen (its live text, the reply itself, or
    /// one written beside the task); nil when the turn said nothing of its own.
    public var firstWordsMs: Int?
    /// Continuous listening, once the owner's voice was learned: whose voice the sentence was, `owner`, `other` or `unsure`;
    /// nil otherwise.
    public var speaker: String?
    /// With `speaker`, what it was decided on (`SentenceSpeaker.measure`): how like the learned voice the sentence was (2 decimals)
    /// and the seconds of speech in it (1 decimal), nil when not known; and whether the answer was not there in time.
    public var speakerScore: Double?
    public var speakerSeconds: Double?
    public var speakerLate: Bool
    /// One per `record.actions`: milliseconds from the end of speech (the clock of `record.marks`) to when its outcome was
    /// recorded, whatever the outcome.
    public var actionMs: [Int]
    /// Continuous listening: how long the addressee judge took over the sentence, in milliseconds; nil when it was not asked.
    public var judgeMs: Int?
    /// It was asked before the sentence was known to be over: `judgeMs` ran, in part, while its silence was waited for.
    public var judgedEarly: Bool
    /// How long before the sentence was over the app it needs was asked to open, in milliseconds (`Session+HeadStart`); that open is the
    /// first of `record.actions`. nil when there was no such head start.
    public var headStartMs: Int?
    /// The planner's first request was sent before the turn (`PreparedScreen`), this long before the turn was ready to send it itself;
    /// nil when it was not, or its answer could not be used.
    public var askedAheadMs: Int?
    /// Why the planner went on where the fast executor stopped: `cut-short` (its answer broke off or was no plan), `nothing-done`,
    /// `rest-left`; nil when it did not.
    public var handOver: String?
    /// Continuous listening: how many sentences were let go since the last turn, by reason. Numbers alone: never a word of them.
    public var letGo: [String: Int]
    /// The sentence was heard while people seemed to be talking to each other (`Session+PeopleTalking`).
    public var peopleTalking: Bool
    /// The requests to the model that ended since the line before.
    public var requests: [RequestReport]
    /// Continuous listening: from the sentence's last word to when it was taken as over, where the clocks of `record.marks` start.
    public var closingSilenceMs: Int?
    /// The background task this turn launched, or the one that ended.
    public var task: JournalTask?

    public static let maxReplyLength = 300
    /// The record's mark (`TurnRecord.marks`) with the turn's total time in confirmation panels, in
    /// milliseconds: a duration next to the clocks, written only when a panel was shown.
    public static let confirmationWaitMark = "confirmationWait"

    public init(
        outcomeReasons: [String] = [], confirmations: [JournalConfirmation?] = [], confirmationWaitMs: Int = 0,
        reply: String? = nil, ended: String? = nil, pureAnswer: Bool = false, instructions: [JournalInstruction] = [],
        observationRejected: String? = nil, guided: Bool = false, pointsShown: Int = 0, guidanceWaitMs: Int = 0,
        earlyClose: Bool = false, speechToRouteMs: Int? = nil, holds: Int = 0, holdMs: Int = 0,
        waitsCut: Int = 0, firstWordsMs: Int? = nil, speaker: String? = nil,
        speakerScore: Double? = nil, speakerSeconds: Double? = nil, speakerLate: Bool = false, actionMs: [Int] = [],
        judgeMs: Int? = nil, judgedEarly: Bool = false, headStartMs: Int? = nil,
        askedAheadMs: Int? = nil, handOver: String? = nil, letGo: [String: Int] = [:], peopleTalking: Bool = false,
        requests: [RequestReport] = [], closingSilenceMs: Int? = nil, task: JournalTask? = nil
    ) {
        self.outcomeReasons = outcomeReasons
        self.confirmations = confirmations
        self.confirmationWaitMs = confirmationWaitMs
        self.reply = reply
        self.ended = ended
        self.pureAnswer = pureAnswer
        self.instructions = instructions
        self.observationRejected = observationRejected
        self.guided = guided
        self.pointsShown = pointsShown
        self.guidanceWaitMs = guidanceWaitMs
        self.earlyClose = earlyClose
        self.speechToRouteMs = speechToRouteMs
        self.holds = holds
        self.holdMs = holdMs
        self.waitsCut = waitsCut
        self.firstWordsMs = firstWordsMs
        self.speaker = speaker
        self.speakerScore = speakerScore
        self.speakerSeconds = speakerSeconds
        self.speakerLate = speakerLate
        self.actionMs = actionMs
        self.judgeMs = judgeMs
        self.judgedEarly = judgedEarly
        self.headStartMs = headStartMs
        self.askedAheadMs = askedAheadMs
        self.handOver = handOver
        self.letGo = letGo
        self.peopleTalking = peopleTalking
        self.requests = requests
        self.closingSilenceMs = closingSilenceMs
        self.task = task
    }
}

/// One journal line: the record's own keys, plus `outcomeReasons` and the other details.
struct ReasonedJournalLine: Encodable {
    let record: TurnRecord
    let outcomeReasons: [String]
    var confirmations: [JournalConfirmation?] = []
    var confirmationWaitMs = 0
    var reply: String?
    var ended: String?
    var pureAnswer = false
    var instructions: [JournalInstruction] = []
    var observationRejected: String?
    var guided = false
    var pointsShown = 0
    var guidanceWaitMs = 0
    var earlyClose = false
    var speechToRouteMs: Int?
    var holds = 0
    var holdMs = 0
    var waitsCut = 0
    var firstWordsMs: Int?
    var speaker: String?
    var speakerScore: Double?
    var speakerSeconds: Double?
    var speakerLate = false
    var actionMs: [Int] = []
    var judgeMs: Int?
    var judgedEarly = false
    var headStartMs: Int?
    var askedAheadMs: Int?
    var handOver: String?
    var letGo: [String: Int] = [:]
    var peopleTalking = false
    var requests: [RequestReport] = []
    var closingSilenceMs: Int?
    var task: JournalTask?

    private enum Key: String, CodingKey {
        case outcomeReasons, confirmations, confirmationWaitMs, reply, ended, pureAnswer, instructions, observationRejected
        case guided, pointsShown, guidanceWaitMs, earlyClose, speechToRouteMs
        case holds, holdMs, waitsCut, firstWordsMs, speaker, speakerScore, speakerSeconds, speakerLate, actionMs, judgeMs, judgedEarly, headStartMs
        case askedAheadMs, handOver, letGo, peopleTalking, requests, closingSilenceMs, task
    }

    func encode(to encoder: Encoder) throws {
        try record.encode(to: encoder)
        var container = encoder.container(keyedBy: Key.self)
        try container.encode(outcomeReasons, forKey: .outcomeReasons)
        // Explicit nulls: one entry per action.
        try container.encode(confirmations, forKey: .confirmations)
        try container.encode(confirmationWaitMs, forKey: .confirmationWaitMs)
        try container.encodeIfPresent(reply, forKey: .reply)
        try container.encodeIfPresent(ended, forKey: .ended)
        if pureAnswer { try container.encode(true, forKey: .pureAnswer) }
        if !instructions.isEmpty { try container.encode(instructions, forKey: .instructions) }
        try container.encodeIfPresent(observationRejected, forKey: .observationRejected)
        // A guided run only: the marks and the waits come with it.
        if guided {
            try container.encode(true, forKey: .guided)
            try container.encode(pointsShown, forKey: .pointsShown)
            try container.encode(guidanceWaitMs, forKey: .guidanceWaitMs)
        }
        if earlyClose { try container.encode(true, forKey: .earlyClose) }
        try container.encodeIfPresent(speechToRouteMs, forKey: .speechToRouteMs)
        if holds > 0 {
            try container.encode(holds, forKey: .holds)
            try container.encode(holdMs, forKey: .holdMs)
        }
        if waitsCut > 0 { try container.encode(waitsCut, forKey: .waitsCut) }
        try container.encodeIfPresent(firstWordsMs, forKey: .firstWordsMs)
        try container.encodeIfPresent(speaker, forKey: .speaker)
        try container.encodeIfPresent(speakerScore, forKey: .speakerScore)
        try container.encodeIfPresent(speakerSeconds, forKey: .speakerSeconds)
        if speakerLate { try container.encode(true, forKey: .speakerLate) }
        if !actionMs.isEmpty { try container.encode(actionMs, forKey: .actionMs) }
        try container.encodeIfPresent(judgeMs, forKey: .judgeMs)
        if judgedEarly { try container.encode(true, forKey: .judgedEarly) }
        try container.encodeIfPresent(headStartMs, forKey: .headStartMs)
        try container.encodeIfPresent(askedAheadMs, forKey: .askedAheadMs)
        try container.encodeIfPresent(closingSilenceMs, forKey: .closingSilenceMs)
        try container.encodeIfPresent(handOver, forKey: .handOver)
        if !letGo.isEmpty { try container.encode(letGo, forKey: .letGo) }
        if peopleTalking { try container.encode(true, forKey: .peopleTalking) }
        if !requests.isEmpty { try container.encode(requests, forKey: .requests) }
        try container.encodeIfPresent(task, forKey: .task)
    }

    /// Exactly one entry per action: missing ones are null, extra ones dropped.
    static func aligned(_ confirmations: [JournalConfirmation?], to actions: [String]) -> [JournalConfirmation?] {
        actions.indices.map { $0 < confirmations.count ? confirmations[$0] : nil }
    }

    /// Exactly one reason per outcome: missing ones are "", extra ones dropped.
    static func aligned(_ reasons: [String], to outcomes: [String]) -> [String] {
        outcomes.indices.map { $0 < reasons.count ? reasons[$0] : "" }
    }
}

/// `JSONLJournal`'s files and lines (`yyyy-MM-dd.jsonl` per day of `startedAt`, local time; directory 0700,
/// files 0600; append-only with `O_APPEND` under a lock, so lines never interleave; ISO-8601 dates, sorted
/// keys), each line with `outcomeReasons`. `append` never throws: a journal failure must not break a turn.
public final class ReasonedJSONLJournal: ReasonedJournalWriting, @unchecked Sendable {
    public let directory: URL
    private let timeZone: TimeZone
    private let lock = NSLock()
    private var failures = 0

    public convenience init(directory: URL) {
        self.init(directory: directory, timeZone: .current)
    }

    init(directory: URL, timeZone: TimeZone) {
        self.directory = directory
        self.timeZone = timeZone
    }

    /// Appends failed since creation (encoding or I/O): the owner is told of the first (`Session.tellOfUnwrittenJournal`).
    var writeFailures: Int {
        lock.lock()
        defer { lock.unlock() }
        return failures
    }

    /// An API key read aloud or typed in the wrong place is in no line, wherever in it the words are. None of its characters is escaped in JSON.
    private static func withoutKeys(_ line: Data) -> Data {
        guard let text = String(data: line, encoding: .utf8), text.contains("sk-ant-") else { return line }
        return Data(text.replacingOccurrences(of: #"sk-ant-[A-Za-z0-9_\-]+"#, with: "[redacted]", options: .regularExpression).utf8)
    }

    /// Without reasons: every entry "".
    public func append(_ record: TurnRecord) {
        append(record, details: JournalDetails())
    }

    public func append(_ record: TurnRecord, outcomeReasons: [String]) {
        append(record, details: JournalDetails(outcomeReasons: outcomeReasons))
    }

    public func append(_ record: TurnRecord, details: JournalDetails) {
        var record = record
        // JSON has no NaN or infinity: keep the line rather than lose it.
        if !record.costUSD.isFinite { record.costUSD = 0 }
        let line = ReasonedJournalLine(
            record: record,
            outcomeReasons: ReasonedJournalLine.aligned(details.outcomeReasons, to: record.outcomes),
            confirmations: ReasonedJournalLine.aligned(details.confirmations, to: record.actions),
            confirmationWaitMs: max(0, details.confirmationWaitMs),
            reply: details.reply.map { Self.clip($0, JournalDetails.maxReplyLength) },
            ended: details.ended,
            pureAnswer: details.pureAnswer,
            instructions: details.instructions.map {
                JournalInstruction(text: Self.clip($0.text, InstructionQueue.maxLength), at: $0.at, delivery: $0.delivery)
            },
            observationRejected: details.observationRejected.map { Self.clip($0, Messages.detailedErrorMaxLength) },
            guided: details.guided,
            pointsShown: max(0, details.pointsShown),
            guidanceWaitMs: max(0, details.guidanceWaitMs),
            earlyClose: details.earlyClose,
            speechToRouteMs: details.speechToRouteMs.map { max(0, $0) },
            holds: max(0, details.holds),
            holdMs: max(0, details.holdMs),
            waitsCut: max(0, details.waitsCut),
            firstWordsMs: details.firstWordsMs.map { max(0, $0) },
            speaker: details.speaker,
            // JSON has no NaN or infinity here either.
            speakerScore: details.speakerScore.flatMap { $0.isFinite ? $0 : nil },
            speakerSeconds: details.speakerSeconds.flatMap { $0.isFinite ? $0 : nil },
            speakerLate: details.speakerLate,
            // All of them or none: a time is never made up.
            actionMs: details.actionMs.count == record.actions.count ? details.actionMs.map { max(0, $0) } : [],
            judgeMs: details.judgeMs.map { max(0, $0) },
            judgedEarly: details.judgedEarly,
            headStartMs: details.headStartMs.map { max(0, $0) },
            askedAheadMs: details.askedAheadMs.map { max(0, $0) },
            handOver: details.handOver,
            letGo: details.letGo,
            peopleTalking: details.peopleTalking,
            requests: details.requests,
            closingSilenceMs: details.closingSilenceMs.map { max(0, $0) },
            task: details.task
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let encoded = try? encoder.encode(line) else {
            countFailure()
            return
        }
        var data = Self.withoutKeys(encoded)
        data.append(0x0A)

        lock.lock()
        defer { lock.unlock() }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            try Self.appendBytes(data, to: fileURL(for: record.startedAt))
        } catch {
            failures += 1
        }
    }

    /// At most `maxLength` characters, an ellipsis included.
    static func clip(_ text: String, _ maxLength: Int) -> String {
        text.count <= maxLength ? text : String(text.prefix(max(0, maxLength - 1))) + "…"
    }

    func fileURL(for date: Date) -> URL {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        let name = String(format: "%04d-%02d-%02d.jsonl", day.year ?? 0, day.month ?? 0, day.day ?? 0)
        return directory.appendingPathComponent(name, isDirectory: false)
    }

    private func countFailure() {
        lock.lock()
        failures += 1
        lock.unlock()
    }

    private struct WriteError: Error {
        let code: Int32
    }

    private static func appendBytes(_ data: Data, to url: URL) throws {
        let descriptor = open(url.path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw WriteError(code: errno) }
        defer { close(descriptor) }
        try data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            guard let base = buffer.baseAddress else { return }
            var offset = 0
            while offset < buffer.count {
                let written = write(descriptor, base + offset, buffer.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    throw WriteError(code: errno)
                }
                offset += written
            }
        }
    }
}

extension Session {
    /// The first time the journal could not be written, the owner is told: otherwise it would be found empty the day it is needed.
    func tellOfUnwrittenJournal() {
        guard let journal = deps.journal as? ReasonedJSONLJournal, journal.writeFailures > 0,
              shared.withLock({ state in defer { state.toldOfJournal = true }; return !state.toldOfJournal }) else { return }
        emit(.aside(Messages.journalNotWritten, done: true))
    }
}
