// Start while speaking (K2, continuous listening only): live partial transcripts of the open sentence. They
// are shown when they look like a command, a stop word in one stops the running turn at once, and a complete
// instant command closes its sentence early. The final transcript stays the only thing that runs. Every wait
// is bounded.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

extension EventLog {
    var speechPartials: [String] {
        all.compactMap { event in
            if case .partial(let text) = event { return text }
            return nil
        }
    }
}

extension ListeningRig {
    /// Partial `text` of segment `segment` arrives; waits until the session has taken it in (bounded).
    func sayPartial(_ text: String, segment: Int, stable: Bool = false, covers: Bool = false) async -> Bool {
        listener.sayPartial(text, segment: segment, stable: stable, covers: covers)
        return await eventually {
            session.shared.withLock { $0.openMic.partial.map { $0.id == segment && $0.text == text } ?? false }
        }
    }
}

/// A turn that holds until `release` (a planner step), so speech arrives while it runs.
private func heldTurnRig(_ texts: [String], release: Latch, entered: Latch) async throws -> ListeningRig {
    let planner = FakePlanner([.call { entered.signal(); await release.wait() }], outcome: .done(summary: "Ok."))
    return try await ListeningRig.make(
        texts, mode: .act, reader: FakeReader(PlannerSample.snapshot()),
        escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
        spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame)
    )
}

// MARK: - The setting

@Suite("Start while speaking — the setting")
struct QuickReactionSettingTests {
    @Test("«listening.quickReaction»: a real Bool, true by default, in the summary when the owner set it")
    func setting() throws {
        #expect(SharedSettings.Key.quickReaction == "listening.quickReaction")
        #expect(SharedSettings.defaultQuickReaction)
        #expect(SharedSettings().quickReaction)
        #expect(Harness().session.deps.quickReaction)

        let name = "test.onlysky.quickReaction.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(false, forKey: SharedSettings.Key.quickReaction)
        let off = SharedSettings.load(from: defaults)
        #expect(!off.quickReaction)
        #expect(off.summary.contains("reazione mentre parli: no"))
        // A number is not a switch (removed first: UserDefaults does not overwrite `false` with an equal 0).
        defaults.removeObject(forKey: SharedSettings.Key.quickReaction)
        defaults.set(0, forKey: SharedSettings.Key.quickReaction)
        #expect(SharedSettings.load(from: defaults).quickReaction)
    }

    @Test("On: partials are switched on with the session's transcriber; off: switched off, nothing else")
    func optIn() async throws {
        let rig = try await ListeningRig.make([])
        #expect(rig.listener.partialCalls == [.transcriber(true)])
        let off = try await ListeningRig.make([], quickReaction: false)
        #expect(off.listener.partialCalls == [.transcriber(false)])
    }
}

// MARK: - What the owner sees

@Suite("Start while speaking — the sentence forming")
struct PartialDisplayTests {
    @Test("A partial that looks like a command is shown as it forms; speech that would be ignored never is (it clears the bar)")
    func shownWhenLikely() async throws {
        let rig = try await ListeningRig.make([])
        #expect(await rig.sayPartial("scorri giù", segment: 1))
        #expect(await rig.sayPartial("scorri giù", segment: 1, stable: true))
        // The stable repeat was taken in (it asked for the early close) and not sent to the bar again.
        #expect(await eventually { rig.listener.partialCalls.contains(.closeEarly(1)) })
        #expect(rig.events.speechPartials == ["scorri giù"])
        rig.listener.closeOpenSegment()
        #expect(await rig.sayPartial("Marco, vieni a tavola che è pronto", segment: 2))
        #expect(await eventually { rig.events.speechPartials == ["scorri giù", ""] })
        #expect(await rig.sayPartial("Marco, vieni a tavola che è pronto subito", segment: 2))
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.events.speechPartials == ["scorri giù", ""])
    }

    @Test("A partial of a segment that has already ended is dropped")
    func staleDropped() async throws {
        let rig = try await ListeningRig.make([])
        // The listener's open segment is 2 by the time segment 1's partial is read.
        rig.listener.sayPartial("apri Safari", segment: 2)
        rig.listener.sayPartial("scorri giù", segment: 1, open: 2)
        rig.listener.sayPartial("apri Safari subito", segment: 2)
        #expect(await eventually { rig.events.speechPartials.last == "apri Safari subito" })
        #expect(!rig.events.speechPartials.contains("scorri giù"))
    }

    @Test("OnlySky's own voice in a partial is never shown")
    func ownVoiceHidden() async throws {
        let rig = try await ListeningRig.make([])
        let now = rig.harness.clock.current
        rig.session.shared.withLock { $0.openMic.noteSpoken("apri le impostazioni", now: now, window: 5) }
        rig.listener.sayPartial("apri le impostazioni", segment: 1)
        #expect(await rig.sayPartial("scorri giù", segment: 1))
        #expect(await eventually { rig.events.speechPartials == ["scorri giù"] })
    }

    @Test("A shown partial whose sentence leads to nothing visible is cleared with .partial(\"\")")
    func clearedWhenNothing() async throws {
        let rig = try await ListeningRig.make([""])
        #expect(await rig.sayPartial("scorri giù", segment: 1))
        await rig.hear(0)
        #expect(await eventually { rig.events.speechPartials == ["scorri giù", ""] })
        #expect(rig.events.records.isEmpty)
    }

    @Test("Quick reaction off: partials are not shown, close nothing and stop nothing")
    func off() async throws {
        let rig = try await ListeningRig.make(["scorri giù"], quickReaction: false)
        rig.listener.sayPartial("scorri giù", segment: 1, stable: true)
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.events.speechPartials.isEmpty)
        #expect(rig.listener.partialCalls == [.transcriber(false)])
        #expect(await rig.hearTurn(0))
        #expect(rig.harness.journal.details.last??.earlyClose == false)
    }
}

// MARK: - Stop words

@Suite("Start while speaking — a stop word acts on a partial")
struct PartialStopTests {
    @Test("While a turn runs, «ferma» in a partial stops it at once; the sentence's final then starts nothing")
    func stopsAtOnce() async throws {
        let release = Latch()
        let entered = Latch()
        let rig = try await heldTurnRig(["ferma"], release: release, entered: entered)
        defer { release.signal() }
        let turn = beginTurn(rig.harness)
        #expect(await eventually { entered.isOpen })

        #expect(await rig.sayPartial("ferma", segment: 1))
        // The turn ends on the partial: no final was heard yet (its planner step is cancelled, not released).
        #expect(await turnsEnded(rig.harness))
        #expect(await turnFinished(turn, rig.harness))
        #expect(rig.harness.journal.records.first?.error == Messages.stoppedByVoice)
        #expect(await eventually { rig.listener.partialCalls.contains(.closeEarly(1)) })

        // The final of that sentence: dropped, the partial cleared.
        rig.listener.hear(0)
        #expect(await eventually { rig.events.speechPartials.last == "" })
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.events.records.count == 1)
        #expect(!rig.events.routes.contains(.stop))
        #expect(!rig.events.heard.contains("ferma"))
        #expect(rig.harness.journal.records.allSatisfy { $0.utterance != "ferma" })
        #expect(rig.harness.journal.records.first?.error == Messages.stoppedByVoice)
    }

    @Test("The stop drops the instructions queued for the stopped turn: none becomes the next turn")
    func stopDropsInstructions() async throws {
        let release = Latch()
        let entered = Latch()
        let rig = try await heldTurnRig(["OnlySky, scorri giù"], release: release, entered: entered)
        defer { release.signal() }
        let turn = beginTurn(rig.harness)
        #expect(await eventually { entered.isOpen })
        await rig.hear(0)
        #expect(await eventually { rig.events.all.contains(.instructionQueued("OnlySky, scorri giù")) })
        #expect(await rig.sayPartial("ferma", segment: 5))
        #expect(await turnsEnded(rig.harness))
        #expect(await turnFinished(turn, rig.harness))
        try? await Task.sleep(for: .milliseconds(40))
        // No turn started from it (one would show `.heard`), and the stopped turn's record says it was dropped.
        #expect(rig.events.heard == [Sample.modelUtterance])
        #expect(rig.harness.journal.details.first??.instructions.map(\.delivery) == [.discarded])
    }

    @Test("The stop ends the task: the session's memory is cleared once the stopped turn is over")
    func stopForgetsTurns() async throws {
        let release = Latch()
        let entered = Latch()
        let rig = try await heldTurnRig([], release: release, entered: entered)
        defer { release.signal() }
        await rig.harness.run("scorri giù")
        #expect(!rig.session.shared.withLock { $0.memory.recent(now: rig.harness.clock.current).isEmpty })
        let turn = beginTurn(rig.harness)
        #expect(await eventually { entered.isOpen })
        #expect(await rig.sayPartial("ferma", segment: 6))
        #expect(await turnsEnded(rig.harness, 2))
        #expect(await turnFinished(turn, rig.harness))
        #expect(await eventually { rig.session.shared.withLock { $0.memory.recent(now: rig.harness.clock.current).isEmpty } })
    }

    @Test("With no turn running a stop word in a partial does nothing: its final decides, as today")
    func idleStopWaitsForFinal() async throws {
        let rig = try await ListeningRig.make(["ferma"])
        #expect(await rig.sayPartial("ferma", segment: 1, stable: true))
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.events.records.isEmpty)
        #expect(await rig.hearTurn(0))
        #expect(rig.events.routes == [.stop])
    }

    @Test("A partial that is not a stop word never acts while a turn runs")
    func otherPartialsNeverAct() async throws {
        let release = Latch()
        let entered = Latch()
        let rig = try await heldTurnRig([], release: release, entered: entered)
        defer { release.signal() }
        let turn = beginTurn(rig.harness)
        #expect(await eventually { entered.isOpen })
        #expect(await rig.sayPartial("OnlySky, scorri giù", segment: 1, stable: true))
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.session.shared.withLock { $0.turn?.cancelReason } == nil)
        #expect(!rig.events.all.contains { if case .instructionQueued = $0 { true } else { false } })
        release.signal()
        #expect(await turnsEnded(rig.harness))
        #expect(await turnFinished(turn, rig.harness))
        #expect(rig.harness.journal.records.first?.error == nil)
    }
}

// MARK: - Early close

@Suite("Start while speaking — early close")
struct EarlyCloseTests {
    @Test("A stable partial that is a complete instant command closes its sentence early; the final runs")
    func closesEarly() async throws {
        let rig = try await ListeningRig.make(["scorri giù"])
        #expect(await rig.sayPartial("scorri giù", segment: 1))
        #expect(rig.listener.partialCalls == [.transcriber(true)])
        rig.harness.advance(seconds: 0.2)
        #expect(await rig.sayPartial("scorri giù", segment: 1, stable: true))
        #expect(await eventually { rig.listener.partialCalls == [.transcriber(true), .closeEarly(1)] })
        rig.harness.advance(seconds: 0.3)
        #expect(await rig.hearTurn(0))

        #expect(rig.events.heard == ["scorri giù"])
        let details = try #require(rig.harness.journal.details.last ?? nil)
        #expect(details.earlyClose)
        // From the first partial that already had the final words to routing.
        #expect(details.speechToRouteMs == 500)
    }

    @Test("«OnlySky, …» that parses as an instant command closes early; so does a question with its mark; a likely command does not",
          arguments: [
              ("OnlySky, scorri giù", true), ("apri Safari", true), ("cerca un regalo su Amazon", false), ("che ore sono?", true),
              // Named, so a command for sure, but not an instant one: its final may still change what runs.
              ("OnlySky, cerca un regalo su Amazon", false),
          ])
    func whatIsCertain(text: String, closes: Bool) async throws {
        let rig = try await ListeningRig.make([])
        #expect(await rig.sayPartial(text, segment: 7, stable: true))
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.listener.partialCalls.contains(.closeEarly(7)) == closes)
    }

    @Test("With all its words there (`coversSpeech`), once is enough: a certain one closes at once, one that sounds finished a little later",
          arguments: [
              ("scorri giù", FakeListener.PartialCall.closeEarly(7)), ("che ore sono?", .closeEarly(7)),
              ("Cerca un regalo su Amazon.", .closeLikely(7)), ("OnlySky, cerca un regalo su Amazon.", .closeLikely(7)),
              ("Aprimi un documento di Google.", .closeLikely(7)),
              ("Cerca un regalo su Amazon", .closeLikely(7)),
              ("Cerca un regalo su Amazon e.", .expectMore(7)), ("Cerca un regalo su Amazon e", .expectMore(7)), ("Apri la", .expectMore(7)), ("Search for flights to", .expectMore(7)),
              // A text to write stops where it stops: here it is not over.
              ("Scrivi ci vediamo domani con", .expectMore(7)),
              ("Scrivi a Marco che arrivo tardi", nil), ("Marco, vieni a tavola che è pronto.", nil),
          ] as [(String, FakeListener.PartialCall?)])
    func allTheWords(text: String, call: FakeListener.PartialCall?) async throws {
        let rig = try await ListeningRig.make([])
        #expect(await rig.sayPartial(text, segment: 7, covers: true))
        if let call {
            #expect(await eventually { rig.listener.partialCalls == [.transcriber(true), call] })
        } else {
            try? await Task.sleep(for: .milliseconds(20))
            #expect(rig.listener.partialCalls == [.transcriber(true)])
        }
    }

    @Test("Sounding finished is only asked for with all the words there, once; a certain request may follow, never the other way round")
    func degrees() async throws {
        let rig = try await ListeningRig.make([])
        #expect(await rig.sayPartial("Cerca un regalo su Amazon.", segment: 3, stable: true))
        #expect(await rig.sayPartial("Cerca un regalo su Amazon.", segment: 3, covers: true))
        #expect(await rig.sayPartial("Cerca un regalo su Amazon.", segment: 3, stable: true, covers: true))
        #expect(await rig.sayPartial("Apri Safari.", segment: 3, covers: true))
        #expect(await rig.sayPartial("Apri Safari.", segment: 3, stable: true, covers: true))
        #expect(await eventually { rig.listener.partialCalls == [.transcriber(true), .closeLikely(3), .closeEarly(3)] })
    }

    @Test("More is expected only once all that was said is in the text, at every silence it comes back in; never of a stop word")
    func moreExpected() async throws {
        let rig = try await ListeningRig.make([])
        #expect(await rig.sayPartial("Apri", segment: 3, stable: true))
        #expect(await rig.sayPartial("Apri", segment: 3, covers: true))
        // A cough: speech for the microphone, no new word. The silence after it is waited for as long.
        #expect(await rig.sayPartial("Apri", segment: 3, covers: true))
        #expect(await rig.sayPartial("Apri Safari", segment: 3))
        #expect(await rig.sayPartial("Apri Safari", segment: 3, covers: true))
        #expect(await eventually { rig.listener.partialCalls == [.transcriber(true), .expectMore(3), .expectMore(3), .closeEarly(3)] })
        #expect(await rig.sayPartial("Basta", segment: 4, covers: true))
        #expect(!rig.listener.partialCalls.contains(.expectMore(4)))
    }

    @Test("A sentence read already is not transcribed again; an empty reading is")
    func readAlready() async throws {
        let rig = try await ListeningRig.make(["scorri su", "scorri su"])
        rig.listener.hear(0, transcript: " scorri giù ")
        #expect(await rig.events.waitForTurns(1))
        #expect(rig.events.heard == ["scorri giù"])
        #expect(rig.script.order.isEmpty)
        rig.listener.hear(1, transcript: "  ")
        #expect(await rig.events.waitForTurns(2))
        #expect(rig.events.heard == ["scorri giù", "scorri su"])
        #expect(rig.script.order == [1])
    }

    @Test("One request per text: the same stable text again asks nothing; new words that are no command ask nothing")
    func oncePerText() async throws {
        let rig = try await ListeningRig.make([])
        #expect(await rig.sayPartial("apri Safari", segment: 3, stable: true))
        #expect(await rig.sayPartial("apri Safari", segment: 3, stable: true))
        #expect(await rig.sayPartial("apri Safari e poi", segment: 3))
        #expect(await rig.sayPartial("apri Safari e poi", segment: 3, stable: true))
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.listener.partialCalls == [.transcriber(true), .closeEarly(3)])
    }

    @Test("A request that lapsed (more words came) is asked again when the new text is also a complete command")
    func askedAgainAfterLapse() async throws {
        let rig = try await ListeningRig.make([])
        #expect(await rig.sayPartial("apri Safari", segment: 3, stable: true))
        #expect(await rig.sayPartial("apri Safari per favore", segment: 3))
        #expect(await rig.sayPartial("apri Safari per favore", segment: 3, stable: true))
        #expect(await eventually { rig.listener.partialCalls == [.transcriber(true), .closeEarly(3), .closeEarly(3)] })
    }

    @Test("While a turn runs, a stable instant command without the name is only likely: no early close")
    func notWhileRunningUnnamed() async throws {
        let release = Latch()
        let entered = Latch()
        let rig = try await heldTurnRig([], release: release, entered: entered)
        defer { release.signal() }
        let turn = beginTurn(rig.harness)
        #expect(await eventually { entered.isOpen })
        #expect(await rig.sayPartial("scorri giù", segment: 4, stable: true))
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.listener.partialCalls == [.transcriber(true)])
        release.signal()
        #expect(await turnsEnded(rig.harness))
        #expect(await turnFinished(turn, rig.harness))
    }

    @Test("The final is what runs: an early close on «scorri giù» whose final says «scorri su» scrolls up")
    func finalDecides() async throws {
        let rig = try await ListeningRig.make(["scorri su"])
        #expect(await rig.sayPartial("scorri giù", segment: 1, stable: true))
        #expect(await rig.hearTurn(0))
        #expect(rig.events.heard == ["scorri su"])
        #expect(rig.events.willPerform == [.scroll(.up, amount: 3)])
        // Closed early, but the final says something else: no measure of when its words were in place.
        let details = try #require(rig.harness.journal.details.last ?? nil)
        #expect(details.earlyClose)
        #expect(details.speechToRouteMs == nil)
    }
}

// MARK: - Journal and privacy

@Suite("Start while speaking — journal and privacy")
struct QuickReactionJournalTests {
    @Test("A sentence heard without partials journals neither earlyClose nor speechToRouteMs")
    func withoutPartials() async throws {
        let rig = try await ListeningRig.make(["scorri giù"])
        #expect(await rig.hearTurn(0))
        let details = try #require(rig.harness.journal.details.last ?? nil)
        #expect(!details.earlyClose)
        #expect(details.speechToRouteMs == nil)
    }

    @Test("Partial text is never journaled: a partial of an ignored sentence leaves no record at all")
    func neverJournaled() async throws {
        let rig = try await ListeningRig.make(["Marco, vieni a tavola"])
        #expect(await rig.sayPartial("Marco, vieni a tavola", segment: 1, stable: true))
        #expect(await rig.hearIgnored(0))
        #expect(rig.harness.journal.records.isEmpty)
        #expect(rig.events.speechPartials.isEmpty)
    }

    @Test("The journal line carries earlyClose and speechToRouteMs only when there is something to say")
    func journalLine() throws {
        let lines = try journalLines([JournalDetails(earlyClose: true, speechToRouteMs: 420), JournalDetails()])
        #expect(lines[0]["earlyClose"] as? Bool == true)
        #expect(lines[0]["speechToRouteMs"] as? Int == 420)
        #expect(lines[1]["earlyClose"] == nil && lines[1]["speechToRouteMs"] == nil)
    }

    @Test("So do firstWordsMs, waitsCut, holds and holdMs")
    func journalLineOfWords() throws {
        let lines = try journalLines([JournalDetails(holds: 2, holdMs: 900, waitsCut: 1, firstWordsMs: 640), JournalDetails()])
        #expect(lines[0]["firstWordsMs"] as? Int == 640)
        #expect(lines[0]["waitsCut"] as? Int == 1)
        #expect(lines[0]["holds"] as? Int == 2 && lines[0]["holdMs"] as? Int == 900)
        #expect(["firstWordsMs", "waitsCut", "holds", "holdMs"].allSatisfy { lines[1][$0] == nil })
    }
}

// MARK: - How a sentence forming on the bar ends

/// Every continuous sentence that showed a partial ends on the bar: with its turn's `.heard`, or `.partial("")`.
@Suite("Start while speaking — the forming sentence always ends")
struct PartialEndingTests {
    private let text = "scorri giù"

    /// A rig whose bar shows `text` for segment 1.
    private func showing(_ texts: [String], spokenReplies: Bool = true) async throws -> ListeningRig {
        let rig = try await ListeningRig.make(texts, spokenReplies: spokenReplies)
        #expect(await rig.sayPartial(text, segment: 1))
        #expect(await eventually { rig.events.speechPartials == [text] })
        return rig
    }

    private func cleared(_ rig: ListeningRig) async -> Bool {
        await eventually { rig.events.speechPartials == [text, ""] }
    }

    @Test("It becomes a turn: the turn's .heard replaces it, no .partial(\"\")")
    func turn() async throws {
        let rig = try await showing([text])
        #expect(await rig.hearTurn(0))
        #expect(rig.events.heard == [text])
        try? await Task.sleep(for: .milliseconds(20))
        #expect(rig.events.speechPartials == [text])
    }

    @Test("Its final is ignored")
    func ignoredFinal() async throws {
        let rig = try await showing(["Marco, vieni a tavola"])
        #expect(await rig.hearIgnored(0))
        #expect(await cleared(rig))
    }

    @Test("Its final is OnlySky's own voice")
    func ownVoiceFinal() async throws {
        let rig = try await showing([text])
        let now = rig.harness.clock.current
        rig.session.shared.withLock { $0.openMic.noteSpoken(text, now: now, window: 5) }
        await rig.hear(0)
        #expect(await cleared(rig))
        #expect(rig.events.records.isEmpty)
    }

    @Test("Its final is empty")
    func emptyFinal() async throws {
        let rig = try await showing([""])
        await rig.hear(0)
        #expect(await cleared(rig))
    }

    @Test("Its final is queued as an instruction for the running turn")
    func queued() async throws {
        let release = Latch()
        let entered = Latch()
        let rig = try await heldTurnRig(["OnlySky, scorri giù"], release: release, entered: entered)
        defer { release.signal() }
        let turn = beginTurn(rig.harness)
        #expect(await eventually { entered.isOpen })
        #expect(await rig.sayPartial("OnlySky, scorri giù", segment: 1))
        #expect(await eventually { rig.events.speechPartials == ["OnlySky, scorri giù"] })
        await rig.hear(0)
        #expect(await eventually { rig.events.speechPartials == ["OnlySky, scorri giù", ""] })
        #expect(await eventually { rig.events.all.contains(.instructionQueued("OnlySky, scorri giù")) })
        release.signal()
        #expect(await turnsEnded(rig.harness, 2))
        #expect(await turnFinished(turn, rig.harness))
    }

    @Test("Listening is switched off mid-sentence")
    func listeningOff() async throws {
        let rig = try await showing([])
        try await rig.session.setContinuousListening(false)
        #expect(await cleared(rig))
    }

    @Test("The kill switch")
    func killSwitch() async throws {
        let rig = try await showing([])
        rig.harness.input.send(.doubleEscape)
        #expect(await cleared(rig))
    }

    @Test("The session stops")
    func sessionStop() async throws {
        let rig = try await showing([])
        rig.session.stop()
        #expect(await cleared(rig))
    }

    @Test("OnlySky speaks (the microphone is muted and the sentence discarded)")
    func muted() async throws {
        let rig = try await showing([], spokenReplies: true)
        rig.session.say("Ecco.")
        #expect(await cleared(rig))
        #expect(rig.session.shared.withLock { $0.openMic.partial } == nil)
    }

    @Test("The listener's stream ends on its own (microphone gone)")
    func streamEnded() async throws {
        let rig = try await showing([])
        rig.listener.endOnItsOwn()
        #expect(await cleared(rig))
    }

    @Test("Push-to-talk takes the microphone")
    func pushToTalk() async throws {
        let rig = try await showing([])
        rig.harness.input.send(.talkDown)
        #expect(await cleared(rig))
        rig.harness.input.send(.talkCancelled)
    }

    @Test("A full backlog drops it (its partial stopping the turn is the stop test's)")
    func backlogOverflow() async throws {
        let hold = Latch()
        let rig = try await ListeningRig.make(["", "", ""], holds: [0: hold], tuning: { $0.openMicBacklog = 1 })
        defer { hold.signal() }
        // Sentence 0 is being transcribed (held); 1 waits; 2 pushes 1 out of the backlog.
        rig.listener.hear(0)
        #expect(await eventually { rig.session.shared.withLock { $0.openMic.processing } })
        #expect(await rig.sayPartial(text, segment: 1))
        rig.listener.hear(1)
        #expect(await eventually { rig.session.shared.withLock { $0.openMic.backlog.count == 1 } })
        rig.listener.hear(2)
        #expect(await cleared(rig))
    }
}

@Suite("Start while speaking — a cancelled transcription is not a failure")
struct TranscriptionCancelledTests {
    private func pushToTalk(_ error: any Error) async throws -> Harness {
        let harness = Harness(mode: .act, transcriber: FakeTranscriber(failure: error))
        try harness.session.start()
        #expect(await eventually { harness.session.voiceStatus == .ready })
        harness.input.send(.talkDown)
        #expect(await eventually { harness.audio.startCount == 1 })
        harness.audio.push([Float](repeating: 0.1, count: 8_000))
        harness.input.send(.talkUp)
        #expect(await eventually { harness.session.state == .idle && harness.transcriber.transcribeCalls > 0 })
        try? await Task.sleep(for: .milliseconds(30))
        return harness
    }

    @Test("Push-to-talk: CancellationError is dropped silently; another error is still shown")
    func cancelled() async throws {
        let cancelled = try await pushToTalk(CancellationError())
        #expect(!cancelled.events.all.contains { if case .failed = $0 { true } else { false } })
        #expect(cancelled.journal.records.isEmpty)
        let failed = try await pushToTalk(URLError(.cannotDecodeContentData))
        #expect(failed.events.all.contains { if case .failed = $0 { true } else { false } })
    }
}
