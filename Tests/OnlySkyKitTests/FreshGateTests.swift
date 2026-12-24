// L1: every action is judged on a table read at most 300 ms before the gate runs. The table read ahead at
// talk-down routes the utterance and feeds the executor's prompt, but is never what the gate judges.
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("The gate judges the screen as it is now")
struct FreshGateTests {
    /// The sample table with focus moved from «Nome» (#6) to a new focused «Elimina account» button (#21).
    static let focusMoved: UISnapshot = {
        var elements = Sample.elements.map { item -> UIElement in
            item.id == 6 ? element(6, "AXTextField", "Nome", x: 10, y: 100, width: 300, height: 24, value: "Mario") : item
        }
        elements.append(element(21, "AXButton", "Opzioni avanzate", x: 400, y: 500, width: 160, height: 30, focused: true))
        return Sample.snapshot(elements: elements, takenAt: 2_000)
    }()

    @Test("Voice: focus moves between talk-down and the first «premi invio» → the gate sees the new focused element")
    func focusMovedDuringSpeech() async throws {
        let scorer = FakeScorer(risk: 0.0)
        let reader = FakeReader(sequence: [Sample.snapshot(), Self.focusMoved])
        let harness = Harness(mode: .act, reader: reader, scorer: scorer, transcriber: FakeTranscriber(text: "premi invio"))
        try harness.session.start()
        #expect(await eventually { harness.session.voiceStatus == .ready })
        await harness.speak()
        #expect(await harness.events.waitForTurns(1))

        #expect(reader.calls == 2)                                   // the read-ahead, then the gate's own
        #expect(scorer.received.map(\.target?.label) == ["Opzioni avanzate"])
        #expect(harness.actor.snapshots.last == Self.focusMoved)    // performed against the same fresh table
    }

    @Test("Typed: a table read just now is fresh enough → no extra read")
    func freshEnoughNoExtraRead() async {
        let scorer = FakeScorer(risk: 0.0)
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        // The read itself takes 200 ms of session time.
        let reader = FakeReader { _ in
            clock.withLock { $0 = $0.addingTimeInterval(0.2) }
            return Sample.snapshot()
        }
        let harness = Harness(mode: .act, reader: reader, scorer: scorer, clock: clock)
        await harness.run("premi invio")

        #expect(reader.calls == 1)
        #expect(scorer.received.map(\.target?.label) == ["Nome"])
        #expect(harness.actor.performed == [.key(KeyChord(modifiers: [], key: "return"))])
    }

    @Test("Typed: a table older than 300 ms when the gate runs → read again, judged on the new one")
    func staleTableReadAgain() async {
        let scorer = FakeScorer(risk: 0.0)
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        // The first read is slow (350 ms of session time), the second one quick.
        let reader = FakeReader { index in
            if index == 0 { clock.withLock { $0 = $0.addingTimeInterval(0.35) } }
            return index == 0 ? Sample.snapshot() : Self.focusMoved
        }
        let harness = Harness(mode: .act, reader: reader, scorer: scorer, clock: clock)
        await harness.run("premi invio")

        #expect(reader.calls == 2)
        #expect(scorer.received.map(\.target?.label) == ["Opzioni avanzate"])
    }

    @Test("Executor: the model's slow answer makes the table old → `#N` re-resolved by identity in a fresh read")
    func executorReResolves() async {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let renumbered = Sample.snapshot(
            elements: [element(1, "AXButton", "Nuovo banner", x: 500, y: 500, width: 80, height: 30)]
                + Sample.elements.map { item in
                    UIElement(id: item.id + 1, role: item.role, label: item.label, value: item.value, frame: item.frame,
                              enabled: item.enabled, focused: item.focused, secure: item.secure)
                },
            takenAt: 2_000
        )
        let reader = FakeReader(sequence: [Sample.snapshot(), renumbered])
        let executor = SlowExecutor(scripts: [["press #3"], ["done"]], clock: clock, seconds: 1.5)
        let harness = Harness(mode: .act, reader: reader, executor: executor, clock: clock)
        await harness.run(Sample.modelUtterance)

        // #3 «Salva» became #4 in the fresh table: element 3 there is «Password», not the one the model saw.
        #expect(reader.calls >= 2)
        #expect(harness.actor.performed.isEmpty)
        #expect(harness.events.skips.contains(Messages.changedElement(3)))
    }

    @Test("Dry-run reads nothing extra (it never acts)")
    func dryRunNoExtraRead() async throws {
        let reader = FakeReader(sequence: [Sample.snapshot(), Self.focusMoved])
        let harness = Harness(mode: .dryRun, reader: reader, transcriber: FakeTranscriber(text: "premi invio"))
        try harness.session.start()
        #expect(await eventually { harness.session.voiceStatus == .ready })
        await harness.speak()
        #expect(await harness.events.waitForTurns(1))
        #expect(reader.calls == 1)
    }
}

/// An executor that takes `seconds` of session time before its lines; `scripts[i]` answers the i-th call
/// (the last one repeats).
final class SlowExecutor: ActionLineStreaming, @unchecked Sendable {
    private let scripts: [[String]]
    private let clock: Locked<Date>
    private let seconds: Double
    private let count = Locked(0)

    init(scripts: [[String]], clock: Locked<Date>, seconds: Double) {
        self.scripts = scripts
        self.clock = clock
        self.seconds = seconds
    }

    var calls: Int { count.current }

    func lines(for turn: ExecutorTurn) -> AsyncThrowingStream<String, Error> {
        clock.withLock { $0 = $0.addingTimeInterval(seconds) }
        let index = count.withLock { value -> Int in
            defer { value += 1 }
            return value
        }
        let lines = scripts[min(index, scripts.count - 1)]
        return AsyncThrowingStream { continuation in
            for line in lines { continuation.yield(line) }
            continuation.finish()
        }
    }
}
