// «Disattiva il microfono» with a call in front, and without one.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private let relaxed = SafetyGate(policy: SafetyPolicy(excludedBundleIDs: ["com.example.vault"], profile: .relaxed))

@Suite("The microphone of a call")
struct CallMicrophoneTests {
    private static func call(_ label: String, host: String = "meet.google.com") -> UISnapshot {
        let button = UIElement(id: 1, role: "AXButton", label: label, value: nil, frame: CGRect(x: 100, y: 700, width: 40, height: 40), enabled: true, focused: false, secure: false)
        return UISnapshot(appName: "Safari", bundleID: "com.apple.Safari", windowTitle: "Meet", elements: [button], takenAt: Date(), pageHost: host)
    }

    @Test("With a call in front «disattiva il microfono» is about the call, and OnlySky goes on listening", arguments: ["Disattiva il microfono.", "Mute the mic."])
    func inCall(_ said: String) async throws {
        let judge = FakeJudge([.forAssistant])
        let rig = try await ListeningRig.make([said], judge: judge, mode: .act, reader: FakeReader(Self.call("Turn off microphone (⌘ + d)")))
        await rig.hear(0)
        #expect(await eventually { rig.harness.actor.performed == [.press(1)] })
        #expect(rig.session.isContinuousListening && judge.calls.count == 1)
    }

    @Test("Said to somebody in the call: nothing changes")
    func toSomebody() async throws {
        let judge = FakeJudge([.notForAssistant])
        let rig = try await ListeningRig.make(["Disattiva il microfono."], judge: judge, mode: .act, reader: FakeReader(Self.call("Turn off microphone")))
        rig.session.openConversationWindow()
        await rig.hear(0)
        #expect(await eventually { rig.events.ignoredSpeech.count == 1 })
        #expect(rig.harness.actor.performed.isEmpty && rig.session.isContinuousListening && judge.calls.count == 1)
    }

    @Test("With no call it is OnlySky's own, as ever; so are the words that can only be about it")
    func ownMicrophone() async throws {
        for (said, screen) in [("Disattiva il microfono.", Self.call("Disattiva microfono", host: "example.com")), ("Smetti di ascoltare.", Self.call("Turn off microphone")), ("Turn off your mic.", Self.call("Turn off microphone"))] {
            let rig = try await ListeningRig.make([said], judge: FakeJudge([.forAssistant]), mode: .act, reader: FakeReader(screen))
            await rig.hear(0)
            #expect(await eventually { !rig.session.isContinuousListening }, "\(said)")
            #expect(rig.harness.actor.performed.isEmpty)
        }
    }

    @Test("Zoom with its buttons out of sight, and the device perhaps off already: no key at all, the planner looks", arguments: ["Disattiva il microfono", "Spegni la videocamera", "Mute my mic", "Turn off my camera"])
    func hidden(_ said: String) async {
        let screen = UISnapshot(appName: "zoom.us", bundleID: "us.zoom.xos", windowTitle: "Zoom Meeting", elements: PlannerSample.elements, takenAt: Date())
        let planner = FakePlanner([], outcome: .done(summary: "Era già spento."))
        let escalation = testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot()))
        let harness = Harness(mode: .act, reader: FakeReader(screen), gate: relaxed, escalation: escalation, capturer: FakeCapturer(frame: PlannerSample.frame))
        await harness.run(said)
        #expect(harness.actor.performed.isEmpty && planner.runs.map(\.goal) == [said])
        let alone = Harness(mode: .act, reader: FakeReader(screen), gate: relaxed)
        await alone.run(said)
        #expect(alone.actor.performed.isEmpty)
    }

    @Test("Said to the open microphone, with the button out of sight: OnlySky goes on listening all the same")
    func hiddenAndHeard() async throws {
        let screen = UISnapshot(appName: "zoom.us", bundleID: "us.zoom.xos", windowTitle: "Zoom Meeting", elements: [], takenAt: Date())
        let judge = FakeJudge([.forAssistant])
        let rig = try await ListeningRig.make(["Disattiva il microfono."], judge: judge, mode: .act, reader: FakeReader(screen))
        await rig.hear(0)
        #expect(await eventually { judge.calls.count == 1 })
        #expect(rig.session.isContinuousListening && rig.harness.actor.performed.isEmpty)
    }

    @Test("One already off is left alone")
    func already() async {
        let harness = Harness(mode: .act, reader: FakeReader(Self.call("Turn on microphone")), gate: relaxed)
        await harness.run("Disattiva il microfono")
        #expect(harness.actor.performed.isEmpty && harness.events.spoken.last == "Il microfono della chiamata è già spento.")
    }
}
