// Showing and teaching in «Azione»: asked where something is or how it is done, the planner that acts points and waits with Guida's own
// mark and wait (`TurnRun+Guidance`), and «fallo tu» puts it back to work in the same task. Fake clock and latches throughout.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

private let here = CGPoint(x: 400, y: 300)
private let teach = "insegnami a mettere la modalità scura"
private let mark = SessionEvent.guidancePoint(point: here, note: "Clicca qui")

private func isFinished(_ event: SessionEvent) -> Bool { if case .finished = event { true } else { false } }

/// The act run's guided part is over: the owner's hands are a takeover again.
private func handedOver(_ harness: Harness) -> Bool { harness.session.shared.withLock { $0.guidedRun == nil } }

@Suite("Azione — showing and teaching")
struct TeachInActTests {
    @Test("The owner's own click is the step, not a takeover: the planner looks again and the task goes on; the mark goes with the end")
    func ownersStep() async throws {
        let planner = FakePlanner([.capture, .point(here, "Clicca qui"), .waitForUser, .capture], outcome: .done(summary: "Ecco fatto."))
        let harness = try guideHarness(planner, mode: .act)
        let turn = beginTurn(harness, teach)
        #expect(await guidanceWaiting(harness))
        #expect(await ownerClicks(harness))
        harness.advance(seconds: 1)
        #expect(await turnFinished(turn, harness))

        #expect(planner.modes == [.act] && planner.waits == [.acted])
        #expect(harness.events.guidance == [mark, .guidanceWaiting(true), .guidanceWaiting(false), .guidanceCleared])
        #expect(harness.actor.performed.isEmpty && harness.capturer.captures == 2)
        #expect(harness.events.spoken.last == "Ecco fatto.")
        let details = try #require(harness.journal.details.first ?? nil)
        #expect(details.guided && details.pointsShown == 1 && details.guidanceWaitMs == 1_000 && details.ended == "done")
    }

    @Test("«Dov'è …»: it points and answers, nothing is clicked; the mark stays after the answer, until the owner clicks")
    func onlyWhere() async throws {
        let planner = FakePlanner([.capture, .point(here, "Clicca qui")], outcome: .done(summary: "È qui."))
        let harness = try guideHarness(planner, mode: .act)
        await harness.run("mostrami dove si attiva la modalità scura")

        #expect(harness.events.guidance == [mark])
        #expect(harness.actor.performed.isEmpty && harness.events.spoken.last == "È qui.")
        #expect(harness.events.all.contains(where: isFinished))
        harness.input.send(.userActivity)
        #expect(await eventually { harness.events.guidance == [mark, .guidanceCleared] })
    }

    @Test("A mark that answered goes when the next task acts; a new mark takes its place")
    func markGivesWay() async throws {
        let planner = FakePlanner([.capture, .point(here, "Clicca qui")], outcome: .done(summary: "È qui."))
        let harness = try guideHarness(planner, mode: .act)
        await harness.run("mostrami dove si attiva la modalità scura")
        await harness.run("mostrami dove si attiva la modalità scura")
        #expect(harness.events.guidance == [mark, mark])
        await harness.run("scorri giù")
        #expect(harness.events.guidance == [mark, mark, .guidanceCleared])
        let all = harness.events.all
        let cleared = try #require(all.firstIndex(of: .guidanceCleared))
        let performed = try #require(all.firstIndex { if case .performed = $0 { true } else { false } })
        #expect(cleared < performed)
    }

    @Test("«Fallo tu», typed while it waits: the same task goes on, acting; the mark goes first")
    func handOverTyped() async throws {
        let planner = FakePlanner(
            [.capture, .point(here, "Clicca qui"), .waitForUser, .capture, .instructions, .perform(PlannerSample.onSalva)], outcome: .done(summary: "Fatto io.")
        )
        let harness = try guideHarness(planner, mode: .act)
        let turn = beginTurn(harness, teach)
        #expect(await guidanceWaiting(harness))
        await harness.session.handle(utterance: "ok, fallo tu")
        #expect(await turnFinished(turn, harness))

        #expect(planner.waits == [.acted] && planner.instructionBatches == [["ok, fallo tu"]])
        #expect(harness.actor.performed == [PlannerSample.onSalva])
        #expect(harness.journal.records.count == 1)
        let all = harness.events.all
        let cleared = try #require(all.firstIndex(of: .guidanceCleared))
        let acts = try #require(all.firstIndex { if case .willPerform = $0 { true } else { false } })
        #expect(cleared < acts)
    }

    @Test("«Fallo tu» between two steps, while it looks at the screen: the same task still, not a new one")
    func handOverBetweenSteps() async throws {
        let (looking, go) = (Latch(), Latch())
        let planner = FakePlanner(
            [.capture, .point(here, "Clicca qui"), .waitForUser, .call { looking.signal(); await go.wait() }, .instructions], outcome: .done(summary: "Fatto io.")
        )
        let harness = try guideHarness(planner, mode: .act)
        let turn = beginTurn(harness, teach)
        #expect(await guidanceWaiting(harness))
        #expect(await ownerClicks(harness))
        harness.advance(seconds: 1)
        await looking.wait()
        await harness.session.handle(utterance: "fallo tu")
        go.signal()
        #expect(await turnFinished(turn, harness))
        #expect(planner.instructionBatches == [["fallo tu"]] && harness.journal.records.count == 1)
    }

    @Test("«Fallo tu» on the open microphone needs no judge; by push-to-talk it does not replace the task")
    func handOverBySpeech() async throws {
        for byKey in [false, true] {
            let planner = FakePlanner([.capture, .point(here, "Clicca qui"), .waitForUser, .capture, .instructions], outcome: .done(summary: "Fatto io."))
            let judge = FakeJudge([])
            let rig = try await ListeningRig.make(
                ["Fallo tu."], judge: judge, mode: .act, reader: FakeReader(PlannerSample.snapshot()),
                escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), pushToTalkText: "fallo tu",
                spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame)
            )
            let turn = beginTurn(rig.harness, teach)
            #expect(await guidanceWaiting(rig.harness))
            if byKey {
                rig.harness.input.send(.talkDown)
                #expect(await eventually { rig.harness.session.state == .listening })
                rig.harness.audio.push([Float](repeating: 0.1, count: 8_000))
                rig.harness.input.send(.talkUp)
            } else {
                rig.listener.hear(0)
            }
            #expect(await turnFinished(turn, rig.harness))
            #expect(planner.waits == [.acted] && planner.instructionBatches.first?.count == 1, "\(byKey)")
            #expect(judge.calls.isEmpty && rig.harness.journal.records.count == 1, "\(byKey)")
        }
    }

    @Test("Once it acts again the owner's hands are a takeover again")
    func takeoverAgain() async throws {
        let (acted, go) = (Latch(), Latch())
        let planner = FakePlanner(
            [.capture, .point(here, "Clicca qui"), .waitForUser, .capture, .perform(PlannerSample.onSalva), .call { acted.signal(); await go.wait() }, .capture]
        )
        let harness = try guideHarness(planner, mode: .act)
        let turn = beginTurn(harness, teach)
        #expect(await guidanceWaiting(harness))
        #expect(await ownerClicks(harness))
        harness.advance(seconds: 1)
        await acted.wait()
        #expect(handedOver(harness) && harness.session.state == .acting)
        harness.input.send(.userActivity)
        #expect(await turnFinished(turn, harness))
        #expect(harness.events.spoken.last == Messages.suspendedByUser && harness.capturer.captures == 2)
    }

    @Test("An action chosen before the owner's last click is not done: the planner looks again first")
    func staleAfterHands() async throws {
        let (waited, go) = (Latch(), Latch())
        let planner = FakePlanner(
            [.capture, .point(here, "Clicca qui"), .waitForUser, .capture, .call { waited.signal(); await go.wait() }, .perform(PlannerSample.onSalva)],
            outcome: .done(summary: "Bene.")
        )
        let harness = try guideHarness(planner, mode: .act)
        let turn = beginTurn(harness, teach)
        #expect(await guidanceWaiting(harness))
        #expect(await ownerClicks(harness))
        harness.advance(seconds: 1)
        await waited.wait()
        // Still teaching: not a takeover, but the screen is no longer what the planner saw.
        harness.input.send(.userActivity)
        #expect(await eventually { harness.session.shared.withLock { $0.ownerHands?.sinceLook } == true })
        go.signal()
        #expect(await turnFinished(turn, harness))
        #expect(planner.results == [.performed(.staleTarget)] && harness.actor.performed.isEmpty)
    }

    @Test("It can teach again after acting: another mark, another wait")
    func teachesAgain() async throws {
        let planner = FakePlanner(
            [.capture, .point(here, "Clicca qui"), .waitForUser, .capture, .perform(PlannerSample.onSalva), .capture, .point(here, "Clicca qui"), .waitForUser],
            outcome: .done(summary: "Bene.")
        )
        let harness = try guideHarness(planner, mode: .act)
        let turn = beginTurn(harness, teach)
        for count in 1...2 {
            #expect(await guidanceWaiting(harness, count))
            #expect(await ownerClicks(harness))
            harness.advance(seconds: 1)
        }
        #expect(await turnFinished(turn, harness))
        #expect(planner.waits == [.acted, .acted] && harness.actor.performed.count == 1)
        #expect(harness.journal.details.first??.pointsShown == 2)
    }

    @Test("Esc while it waits, two steps not done, the cap: a written reply that «continua» takes up, never an error, no «Guida»")
    func waysItEnds() async throws {
        let noAnswer = "Mi sono fermato: ho aspettato due volte, e il passo che ti mostravo non è ancora fatto."
        for (way, line) in [
            ("esc", Messages.teachingEndedByEscape), ("twice", Messages.teachingEndedEarly(noAnswer)), ("cap", Messages.teachingCap(seconds: 5)),
        ] {
            let planner = FakePlanner([.capture, .point(here, "Clicca qui"), .waitForUser, .waitForUser], outcome: .stopped(noAnswer))
            let harness = try guideHarness(planner, mode: .act, tuning: { if way == "cap" { $0.guidanceRunMaxMs = 5_000 } })
            let turn = beginTurn(harness, teach)
            #expect(await guidanceWaiting(harness))
            switch way {
            case "esc": harness.input.send(.escapePressed)
            case "cap": harness.advance(seconds: 6)
            default:
                harness.advance(seconds: 46)
                #expect(await guidanceWaiting(harness, 2))
                harness.advance(seconds: 46)
            }
            #expect(await turnFinished(turn, harness), "\(way)")
            // The events are collected on their own time.
            _ = await harness.events.waitForTurns(1)
            #expect(harness.events.spoken.last == line, "\(way)")
            #expect(!line.contains("Guida") && line.contains("«continua»"))
            #expect(harness.events.failures.isEmpty, "\(way)")
            #expect(harness.session.continuesLastTurn("continua", now: harness.clock.current), "\(way)")
        }
    }

    @Test("Asked to be shown, taught or to draw, no label is clicked and no executor asked: the planner takes it", arguments: [
        ("mostrami dove si attiva la modalità scura", true), ("Fammi vedere come si esporta in PDF", true), ("insegnami a usare i livelli", true),
        ("mi insegni a fare un grafico", true), ("puoi farmi vedere dove sono i download", true), ("OnlySky, mostrami come si fa", true), ("show me where the settings are", true),
        ("teach me to use layers", true), ("guidami nella configurazione della posta", true), ("indicami dove cliccare", true),
        ("cerchia i due errori", true), ("sottolinea il prezzo", true), ("cerchiami il pulsante giusto", true), ("disegna una freccia verso il totale", true),
        ("tieni il punteggio", true), ("fammi una checklist per il viaggio", true),
        ("fammi vedere le foto", false), ("mostrami le notifiche", false), ("clicca Salva", false), ("apri il disegno", false), ("vai a vedere le foto", false),
    ])
    func routed(_ said: String, _ asks: Bool) {
        #expect(Conversation.asksForAnswer(said) == asks)
        // Nor does the quick reply that never sees the screen take it.
        if asks { #expect(!Conversation.wantsOnlyWords(said)) }
    }

    @Test("«Insegnami una poesia» is still only talk")
    func onlyTalk() { #expect(Conversation.wantsOnlyWords("insegnami una poesia")) }
}

@Suite("«Fallo tu»")
struct HandOverPhraseTests {
    @Test("The words that hand the rest over", arguments: [
        ("fallo tu", true), ("Fai tu.", true), ("ok, fallo tu", true), ("no dai, fallo tu per favore", true), ("continua tu", true), ("pensaci tu", true), ("OnlySky, fai tu", true),
        ("vai avanti tu", true), ("finisci tu", true), ("do it yourself", true), ("you do it", true),
        ("fai tu la spesa", false), ("tu", false), ("fatto", false), ("lo faccio io", false), ("continua", false), ("", false),
    ])
    func words(_ said: String, _ handsOver: Bool) { #expect(GuidancePhrases.handsOver(said) == handsOver) }
}
