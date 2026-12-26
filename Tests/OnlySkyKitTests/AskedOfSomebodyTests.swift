// «Puoi cancellare tutto?», said to whoever is at the Mac with a text in front: the judge is asked before anything goes.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyKit

@Suite("Asked of somebody else")
struct AskedOfSomebodyTests {
    private func heard(_ said: String, judge: FakeJudge, app: String = "Pages", bundleID: String = "com.apple.iWork.Pages") async throws -> ListeningRig {
        let text = UIElement(id: 1, role: "AXTextArea", label: "Testo", value: "Tre pagine", frame: CGRect(x: 0, y: 0, width: 600, height: 500), enabled: true, focused: true, secure: false)
        let page = UISnapshot(appName: app, bundleID: bundleID, windowTitle: "Tesi", elements: [text], takenAt: Date(timeIntervalSince1970: 1))
        let rig = try await ListeningRig.make(
            [said], judge: judge, mode: .act, reader: FakeReader(page), escalation: testEscalation(FakePlanner([]), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), spokenReplies: false
        )
        await rig.hear(0)
        return rig
    }

    @Test("Nothing is deleted or closed for a friend", arguments: ["Puoi cancellare tutto?", "Per favore, cancella tutto.", "Cancella tutto.", "Can you delete everything?", "Puoi chiudere Pages?"])
    func forAFriend(_ said: String) async throws {
        let judge = FakeJudge([.notForAssistant])
        let rig = try await heard(said, judge: judge)
        #expect(await eventually { !rig.events.ignoredSpeech.isEmpty })
        #expect(judge.calls.count == 1 && rig.harness.actor.performed.isEmpty)
    }

    @Test("For OnlySky it is done", arguments: [("Puoi cancellare tutto?", 1), ("OnlySky, puoi cancellare tutto?", 0)])
    func forOnlySky(_ said: String, asked: Int) async throws {
        let judge = FakeJudge([.forAssistant])
        let rig = try await heard(said, judge: judge)
        #expect(await eventually { rig.harness.actor.performed.count == 2 })
        #expect(judge.calls.count == asked)
    }
}
