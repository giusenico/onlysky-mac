// «Puoi chiudere la finestra?» in the room, «puoi attivare il microfono?» to who takes part in a call, and a call that goes on behind another app.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("Asked of somebody in the room, or in a call")
struct AskedInACallTests {
    private static func screen(_ labels: [String], host: String?, app: String = "Safari", bundleID: String = "com.apple.Safari") -> UISnapshot {
        let buttons = labels.enumerated().map { index, label in
            UIElement(id: index + 1, role: "AXButton", label: label, value: nil, frame: CGRect(x: 100 + index * 60, y: 700, width: 40, height: 40), enabled: true, focused: false, secure: false)
        }
        return UISnapshot(appName: app, bundleID: bundleID, windowTitle: "Riunione", elements: buttons, takenAt: Date(), pageHost: host)
    }
    private static let meet = screen(["Chat", "Attiva microfono", "Attiva videocamera"], host: "meet.google.com")
    private static let notes = screen([], host: nil, app: "Note", bundleID: "com.apple.Notes")

    private func heard(_ said: String, on screen: UISnapshot, _ judge: FakeJudge, talking: Bool = false, planner: FakePlanner = FakePlanner([]), inCall: Bool = false) async throws -> ListeningRig {
        let rig = try await ListeningRig.make(
            [said], judge: judge, mode: .act, reader: FakeReader(screen), escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), wiring: { $0.seemsInCall = { inCall } }
        )
        if talking { rig.session.openConversationWindow() }
        await rig.hear(0)
        return rig
    }

    @Test("Nothing happens for them, with a call in front or not", arguments: [
        "Puoi chiudere la finestra?", "Potresti chiudere la finestra per favore?", "Mi chiudi la finestra?", "Per favore chiudi la finestra", "Can you close the window?", "Please close the window", "Puoi accendere la videocamera?",
        "Puoi attivare il microfono?", "Mi accendi la videocamera?", "Can you turn on the camera?",
    ], [false, true])
    func forSomebody(_ said: String, talking: Bool) async throws {
        for screen in [Self.meet, Self.screen(["Home", "Sport"], host: "example.com")] {
            let judge = FakeJudge([.notForAssistant])
            let rig = try await heard(said, on: screen, judge, talking: talking)
            #expect(await eventually { rig.events.ignoredSpeech.count == 1 })
            #expect(rig.harness.actor.performed.isEmpty && judge.calls.count == 1)
        }
    }

    @Test("Said to who shares their screen: the call's page is not left, nothing is closed or sent", arguments: ["Can you go back?", "Puoi tornare indietro?", "Can you refresh?", "Puoi chiudere la scheda?", "Can you close the tab?", "Puoi premere invio?"])
    func sharing(_ said: String) async throws {
        let (judge, planner) = (FakeJudge([.notForAssistant]), FakePlanner([], outcome: .done(summary: "Fatto.")))
        let rig = try await heard(said, on: Self.meet, judge, planner: planner)
        #expect(await eventually { rig.events.ignoredSpeech.count == 1 })
        #expect(rig.harness.actor.performed.isEmpty && planner.runs.isEmpty && judge.calls.count == 1)
    }

    @Test("For OnlySky it is done, and with its name nobody is asked", arguments: [("Puoi attivare il microfono?", 1), ("OnlySky, puoi attivare il microfono?", 0)])
    func forOnlySky(_ said: String, asked: Int) async throws {
        let judge = FakeJudge([.forAssistant])
        let rig = try await heard(said, on: Self.meet, judge)
        #expect(await eventually { rig.harness.actor.performed == [.press(2)] })
        #expect(judge.calls.count == asked)
    }

    // MARK: - The screen shown to the others

    private static let share = screen(["Condividi schermo", "Disattiva audio"], host: "meet.google.com")

    @Test("«Puoi condividere lo schermo?», «puoi disattivare l'audio?» to who takes part: nothing, whatever the page's buttons are called", arguments: [
        "Puoi condividere lo schermo?", "Condividi lo schermo.", "Can you share your screen?", "Puoi disattivare l'audio?", "Can you mute the audio?",
    ], [false, true])
    func sharedBySomebody(_ said: String, talking: Bool) async throws {
        let (judge, planner) = (FakeJudge([.notForAssistant]), FakePlanner([], outcome: .done(summary: "Fatto.")))
        let rig = try await heard(said, on: Self.share, judge, talking: talking, planner: planner)
        #expect(await eventually { rig.events.ignoredSpeech.count == 1 })
        #expect(rig.harness.actor.performed.isEmpty && planner.runs.isEmpty && rig.harness.confirmer.asked.isEmpty && judge.calls.count == 1)
    }

    @Test("Asked of OnlySky: the owner's click first, and the panel says why", arguments: ["Condividi lo schermo", "Clicca Condividi schermo"])
    func sharedByOnlySky(_ said: String) async {
        // One is the planner's click, the other a label of the page.
        let escalation = testEscalation(FakePlanner([.perform(.clickPoint(x: 120, y: 720))]), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()))
        let harness = Harness(mode: .act, reader: FakeReader(Self.share), actor: FakeActor(), escalation: escalation, capturer: FakeCapturer(frame: PlannerSample.frame))
        await harness.run(said)
        #expect(harness.confirmer.asked.count == 1 && harness.actor.performed.isEmpty)
        #expect("\(harness.confirmer.asked)".contains("può mostrare il tuo schermo agli altri"))
    }

    // MARK: - A call behind another app

    @Test("«Spegni il microfono» with the call behind: OnlySky goes on listening, and says which microphone is still to be turned off", arguments: ["Disattiva il microfono.", "Spegni il microfono.", "Puoi spegnere il microfono?", "Mute the mic."])
    func callBehind(_ said: String) async throws {
        let planner = FakePlanner([])
        let rig = try await heard(said, on: Self.notes, FakeJudge([.forAssistant]), planner: planner, inCall: true)
        #expect(await eventually { rig.events.spoken.last == Messages.callIsBehind })
        #expect(rig.session.isContinuousListening && rig.harness.actor.performed.isEmpty && planner.runs.isEmpty)
    }

    @Test("Said to somebody in that call: nothing at all")
    func behindForSomebody() async throws {
        let rig = try await heard("Spegni il microfono.", on: Self.notes, FakeJudge([.notForAssistant]), inCall: true)
        #expect(await eventually { rig.events.ignoredSpeech.count == 1 })
        #expect(rig.session.isContinuousListening && !rig.events.spoken.contains(Messages.callIsBehind))
    }

    @Test("In a dictation it is not written: it is answered at once")
    func whileDictating() async throws {
        let writer = DictationWriter(.init())
        let rig = try await ListeningRig.make(["Inizia a dettare", "Spegni il microfono."], judge: FakeJudge([.notForAssistant]), mode: .act, actor: writer.actor, spokenReplies: false, wiring: {
            $0.ui = writer
            $0.seemsInCall = { true }
        })
        #expect(await rig.hearTurn(0))
        #expect(await eventually { rig.session.isDictating })
        await rig.hear(1)
        #expect(await eventually { rig.events.spoken.last == Messages.callIsBehind })
        #expect(rig.session.isContinuousListening && rig.session.isDictating && writer.text.isEmpty)
    }

    @Test("OnlySky's own words turn OnlySky's off, a call or not", arguments: ["Smetti di ascoltare.", "Turn off your mic."])
    func own(_ said: String) async throws {
        let rig = try await heard(said, on: Self.notes, FakeJudge([.notForAssistant]), inCall: true)
        #expect(await eventually { !rig.session.isContinuousListening })
    }

    @Test("In an app whose buttons are not known, the call may be the one in front: the planner looks")
    func otherApps() async throws {
        let planner = FakePlanner([], outcome: .done(summary: "Fatto."))
        let rig = try await heard("Spegni il microfono.", on: Self.screen(["Mute"], host: nil, app: "FaceTime", bundleID: "com.apple.FaceTime"), FakeJudge([.forAssistant]), planner: planner, inCall: true)
        #expect(await eventually { planner.runs.count == 1 })
        #expect(rig.session.isContinuousListening && rig.harness.actor.performed.isEmpty)
    }

    @Test("Typed, the same")
    func typed() async {
        let harness = Harness(mode: .act, reader: FakeReader(Self.notes), wiring: { $0.seemsInCall = { true } })
        await harness.run("Spegni il microfono")
        #expect(harness.events.spoken.last == Messages.callIsBehind && harness.actor.performed.isEmpty)
    }
}
