// The session under random sequences of what happens in a day: speech, the talk key, typing, stops, the microphone and the recogniser that go
// and come back. Whatever the order, it comes to rest, listens if it was asked to, and hears the next sentence.
//
// Each day has its own number, so one that fails can be run again: `ONLYSKY_DAY=2598 ONLYSKY_DAYS=1`, with this suite as the filter. The steps
// are the same each time, how they fall in time is not: a rare failure may need many runs. `ONLYSKY_DAYS=1000` looks further.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

private struct SeededNumbers: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// One session, and what happens to it.
private final class RandomLife {
    enum Step: CaseIterable, Sendable {
        case hear, hearMore, partialThenHear, partialDiscarded, stopWord, talk, talkCancelled, typed, cancel, escape, userActivity
        case microphoneGone, microphoneBack, say, clock, breathe, off, on, recogniserFails, recogniserWorks
    }

    static let texts = [
        "apri Safari", "scorri giù", "compila il modulo con i miei dati", "clicca su Invia", "ferma", "che ore sono", "sì",
        "lascia stare, apri Spotify", "continua", "ieri sera abbiamo mangiato bene", "apri Safari e cerca voli per Roma",
    ]

    let day: UInt64
    let rig: ListeningRig
    private(set) var numbers: SeededNumbers
    private let hints: MicrophoneHints
    private var log: [String] = []
    private var (wanted, segment) = (true, 0)

    init(day: UInt64) async throws {
        self.day = day
        var numbers = SeededNumbers(state: day)
        let hints = MicrophoneHints()
        let actor = FakeActor(outcome: { _, index in index % 7 == 5 ? .failed("no") : index % 11 == 9 ? .staleTarget : .ok })
        let executor = FakeExecutor([
            [.text("scroll down"), .text("done")], [.text("click #5"), .text("done")],
            [.text("scroll down"), .fail(ClaudeError.overloaded)], [.fail(ClaudeError.rateLimited(retryAfter: 3))],
            [.text("key cmd+s"), .text("done")],
        ])
        rig = try await ListeningRig.make(
            Self.texts, judge: FakeJudge([.forAssistant, .notForAssistant, .unknown, .conversation]), mode: .act, executor: executor, actor: actor,
            confirm: numbers.next() % 2 == 0, spokenReplies: numbers.next() % 2 == 0, hints: hints
        )
        (self.numbers, self.hints) = (numbers, hints)
    }

    func number() -> Int { Int(numbers.next() % 30) }

    func live(steps: Int) async {
        let (session, listener, h) = (rig.session, rig.listener, rig.harness)
        let gone = PlatformError.audioUnavailable("nessun dispositivo di ingresso")
        for _ in 0..<steps {
            let step = Step.allCases[Int(numbers.next() % UInt64(Step.allCases.count))]
            let text = Int(numbers.next() % UInt64(Self.texts.count))
            log.append("\(step)(\(text))")
            switch step {
            case .hear, .hearMore: listener.hear(text)
            case .partialThenHear:
                segment += 1
                listener.sayPartial(Self.texts[text], segment: segment, stable: numbers.next() % 2 == 0, covers: numbers.next() % 2 == 0)
                if numbers.next() % 2 == 0 { try? await Task.sleep(for: .milliseconds(3)) }
                listener.hear(text)
            case .partialDiscarded:
                segment += 1
                listener.sayPartial(Self.texts[text], segment: segment)
                listener.discardPartial(segment: segment)
            case .stopWord: listener.hear(4)
            case .talk:
                h.input.send(.talkDown)
                if numbers.next() % 2 == 0 { try? await Task.sleep(for: .milliseconds(3)) }
                h.audio.push([Float](repeating: 0.1, count: 8_000))
                h.input.send(.talkUp)
            case .talkCancelled:
                h.input.send(.talkDown)
                h.input.send(.talkCancelled)
            case .typed:
                let sentence = Self.texts[text]
                Task { await session.handle(utterance: sentence) }
            case .cancel: session.cancel()
            case .escape:
                // The kill switch switches listening off too.
                h.input.send(.escapePressed)
                h.input.send(.doubleEscape)
                try? await Task.sleep(for: .milliseconds(10))
                wanted = false
            case .userActivity: h.input.send(.userActivity)
            case .microphoneGone:
                listener.startError.withLock { $0 = gone }
                listener.endOnItsOwn()
            case .microphoneBack:
                listener.startError.withLock { $0 = nil }
                hints.send()
            case .say: session.say("Fatto, ho aperto tutto.")
            case .clock: h.advance(seconds: Double(numbers.next() % 40))
            case .breathe: try? await Task.sleep(for: .milliseconds(Int(numbers.next() % 15)))
            case .off:
                try? await session.setContinuousListening(false)
                wanted = false
            case .on:
                try? await session.setContinuousListening(true)
                wanted = true
            case .recogniserFails: h.transcriber.error.withLock { $0 = FakeError(message: "x") }
            case .recogniserWorks: h.transcriber.error.withLock { $0 = nil }
            }
        }
    }

    /// Everything is well again, and time passes: it comes to rest, and hears the next sentence. False, and told, when it does not.
    func settles() async -> Bool {
        let (session, listener, h) = (rig.session, rig.listener, rig.harness)
        listener.startError.withLock { $0 = nil }
        h.transcriber.error.withLock { $0 = nil }
        let isQuiet: @Sendable () -> Bool = {
            session.shared.withLock { state in
                state.turn == nil && state.pending == nil && state.capture == nil && state.pushToTalkHold == nil && !state.openMic.processing
                    && state.openMic.dispatched == 0 && state.openMic.speaking == 0 && state.confirmationPending == nil && state.speechHold == nil
                    && !state.instructions.hasPending
            }
        }
        let settled = await eventually(timeout: .seconds(8)) {
            hints.send()
            h.advance(seconds: 1)
            return isQuiet() && session.state == .idle && (!wanted || (session.isContinuousListening && listener.isStarted))
        }
        let left = session.shared.withLock { s in
            "waiting \(s.instructions.items.count) turn \(s.turn != nil) pending \(s.pending != nil) capture \(s.capture != nil) hold \(s.pushToTalkHold != nil) processing \(s.openMic.processing) dispatched \(s.openMic.dispatched) speaking \(s.openMic.speaking) panel \(s.confirmationPending != nil) speechHold \(s.speechHold != nil) status \(s.openMic.status) lost \(s.openMic.isLost) comingBack \(s.openMic.saysItIsComingBack) state \(s.state)"
        }
        #expect(settled, "day \(day), wanted \(wanted), started \(listener.isStarted): \(left)\n\(log.joined(separator: " "))")
        guard settled else { return false }
        // The listener's own switches end where they should: not muted, not held. Waited for: the last events may still be on their way.
        let switches: @Sendable () -> (muted: Bool, held: Bool) = {
            listener.calls.reduce(into: (muted: false, held: false)) { now, call in
                if case .mute(let on) = call { now.muted = on }
                if case .pushToTalk(let on) = call { now.held = on }
            }
        }
        let clean = await eventually(timeout: .seconds(6)) {
            h.advance(seconds: 1)
            let now = switches()
            return isQuiet() && !now.muted && !now.held && session.shared.withLock { $0.openMic.barText } == nil
        }
        #expect(clean, "day \(day) left \(switches()) bar \(session.shared.withLock { $0.openMic.barText } ?? "-") quiet \(isQuiet())\n\(log.joined(separator: " "))")
        if wanted {
            let heard = rig.script.order.count
            listener.hear(0)
            #expect(await eventually { rig.script.order.count > heard }, "day \(day): a sentence is not read\n\(log.joined(separator: " "))")
        }
        return clean
    }
}

@Suite("Random days")
struct RandomDaysTests {
    static let days: [UInt64] = {
        let env = ProcessInfo.processInfo.environment
        let first = env["ONLYSKY_DAY"].flatMap(UInt64.init) ?? 1
        let count = env["ONLYSKY_DAYS"].flatMap(UInt64.init) ?? 60
        return Array(first..<(first + count))
    }()

    @Test("After everything settles it listens if asked to, and nothing is left open", arguments: days)
    func settles(day: UInt64) async throws {
        let life = try await RandomLife(day: day)
        await life.live(steps: 10 + life.number())
        _ = await life.settles()
        life.rig.session.stop()
    }

    /// The most that may be left in anything a session holds: what is kept on purpose (the last turns, the alerts) is less.
    private static let most = 12

    @Test("Hours of it leave nothing behind: what the session holds has a limit, no task is left alive, and it goes when it is let go",
          arguments: days.prefix(6))
    func afterHours(day: UInt64) async throws {
        weak var session: Session?
        do {
            let life = try await RandomLife(day: 10_000 + day)
            session = life.rig.session
            for _ in 0..<4 {
                await life.live(steps: 100)
                guard await life.settles() else { return }
                var held: Holdings { Holdings(life.rig.session.shared.withLock { $0 }) }
                let tooMany = held.counts.filter { $0.value > Self.most }
                #expect(tooMany.isEmpty, "day \(10_000 + day): \(tooMany)")
                // The last sentence, which it has just heard, may still be at work.
                let open: Set = ["inputTask", "openMic.receiver", "openMic.partialReceiver"]
                #expect(await eventually { held.tasks.isSubset(of: open) }, "day \(10_000 + day): \(held.tasks.subtracting(open))")
            }
            life.rig.session.stop()
        }
        #expect(await eventually { session == nil }, "day \(10_000 + day): something still holds the session")
    }
}
