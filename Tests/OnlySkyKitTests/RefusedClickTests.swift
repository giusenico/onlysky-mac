// Clicks refused for a reason OnlySky can see by itself, so that no round of the model is paid for them: the table names a row where
// another control lies on top; the click is for a window beside the app in front.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

private struct Windows: FrontWindowLocating {
    let front: Locked<String>
    /// Whose window is at every point.
    let there: FrontWindow?
    func frontWindow() async -> FrontWindow? { nil }
    func window(at point: CGPoint) async -> FrontWindow? { there }
}

private let firefox = FrontWindow(bundleID: "org.mozilla.firefox", appName: "Firefox", frame: CGRect(x: 0, y: 0, width: 600, height: 400))
private let click = PlannerSample.onSalva

@Suite("A refused click OnlySky can mend itself", .timeLimit(.minutes(1)))
struct RefusedClickTests {
    /// `refusals[i]`: why the i-th click is refused (nil: done).
    private func run(
        _ action: Action = click, refusals: [String?], live: [UIElement?] = [], there: FrontWindow? = nil, confirm: Bool = false,
        opens: Bool = true
    ) async -> (harness: Harness, planner: FakePlanner, actor: FakeActor) {
        let front = Locked(Sample.bundleID)
        let clicks = Locked(0)
        let refusal = Locked<String?>(nil)
        let actor = FakeActor { action, _ in
            if case .open = action {
                if opens { front.withLock { $0 = firefox.bundleID } }
                return .ok
            }
            let index = clicks.withLock { count in defer { count += 1 }; return count }
            let why = index < refusals.count ? refusals[index] : nil
            refusal.withLock { $0 = why }
            return why == nil ? .ok : .staleTarget
        }
        actor.refusalNow.withLock { $0 = { refusal.current } }
        actor.liveAnswers.withLock { $0 = live }
        let planner = FakePlanner([.capture, .perform(action)])
        let harness = Harness(
            mode: .act,
            reader: FakeReader { _ in
                front.current == Sample.bundleID ? PlannerSample.snapshot() : PlannerSample.snapshot(app: "Firefox", bundleID: firefox.bundleID, elements: [])
            },
            actor: actor, confirm: confirm, escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), frontWindow: Windows(front: front, there: there)
        )
        await harness.run(Sample.modelUtterance)
        return (harness, planner, actor)
    }

    @Test("Another control on top of the row: that one is judged, and clicked, without asking the model")
    func theOneOnTop() async {
        let onTop = element(0, "AXButton", "Apri", x: 220, y: 205, width: 20, height: 20)
        let (harness, planner, actor) = await run(refusals: [PointRefusal.rowCovered], live: [onTop])
        #expect(planner.results == [.performed(.ok)])
        #expect(actor.performed == [click, click])
        #expect(actor.pointExpectations.current == [onTop])
        #expect(harness.confirmer.asked.isEmpty)
    }

    @Test("Judged for what it is: a dangerous one is asked about, and not clicked without the owner's yes")
    func dangerousOnTop() async {
        let onTop = element(0, "AXButton", "Elimina account", x: 220, y: 205, width: 20, height: 20)
        let (harness, _, actor) = await run(refusals: [PointRefusal.rowCovered], live: [onTop])
        #expect(harness.confirmer.asked.map(\.targetLabel) == ["Elimina account"])
        #expect(actor.performed == [click])
    }

    @Test("A window of another app there: it comes to the front and the click goes to it", arguments: [PointRefusal.rowCovered, PointRefusal.otherApp])
    func besideTheFrontApp(_ why: String) async {
        let theirs = element(0, "AXButton", "Cerca", x: 220, y: 205, width: 20, height: 20)
        let (harness, planner, actor) = await run(refusals: [why], live: [theirs], there: firefox)
        #expect(planner.results == [.performed(.ok)])
        #expect(actor.performed == [click, .open(app: "Firefox"), click])
        #expect(actor.pointExpectations.current == [theirs])
        #expect(harness.events.failures.isEmpty)
    }

    @Test("The same for the pointer alone, which a scroll starts with")
    func pointer() async {
        let move = Action.movePointer(x: 900, y: 600)
        let (_, planner, actor) = await run(move, refusals: [PointRefusal.otherApp], there: firefox)
        #expect(planner.results == [.performed(.ok)])
        #expect(actor.performed == [move, .open(app: "Firefox"), move])
    }

    @Test("Never an app OnlySky keeps away from, nor itself; nor when it does not come to the front", arguments: ["com.1password.1password", "dev.onlysky.app", "org.mozilla.firefox"])
    func notThose(_ bundleID: String) async {
        let window = FrontWindow(bundleID: bundleID == "dev.onlysky.app" ? CaptureGuard.ownBundleID : bundleID, appName: "Altra", frame: firefox.frame)
        let (_, planner, actor) = await run(refusals: [PointRefusal.otherApp], there: window, opens: false)
        #expect(planner.results == [.performed(.staleTarget)])
        #expect(actor.performed.filter { $0 == click }.count == 1)
        if bundleID != firefox.bundleID { #expect(actor.performed == [click]) }
    }

    @Test("Once: refused again, the model decides; for any other reason, at once")
    func once() async {
        let again = await run(refusals: [PointRefusal.rowCovered, "point: unreadable"], live: [nil])
        #expect(again.planner.results == [.performed(.staleTarget)] && again.actor.performed == [click, click])
        let other = await run(refusals: ["old table"], there: firefox)
        #expect(other.planner.results == [.performed(.staleTarget)] && other.actor.performed == [click])
    }
}
