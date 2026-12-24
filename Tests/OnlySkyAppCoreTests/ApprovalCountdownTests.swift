// The approval countdown while a long typed text is read: for an approval whose text overflows its box,
// every trusted scroll of the box (↓ / Page Down / End from the keyboard, or a wheel/trackpad event from the
// HID system) restarts the 30 s, never past 110 s from the panel's appearance (Kit's own backstop is 120 s).
// Scrolls OnlySky posted never count; approvals that fit keep the plain 30 s.
import Foundation
import OnlySkyContract
import OnlySkyPlatform
import Testing
@testable import OnlySkyAppCore

@Suite("Approval countdown while reading a long text")
@MainActor
struct ApprovalCountdownTests {
    private func make() -> (ApprovalModel, ManualScheduler) {
        let scheduler = ManualScheduler()
        let model = ApprovalModel(scheduler: scheduler, uptime: { scheduler.uptime })
        return (model, scheduler)
    }

    private func begin(_ model: ApprovalModel, text: String = String(repeating: "a", count: 1800)) async -> Task<Bool, Never> {
        let request = ConfirmationRequest(action: .type(element: nil, text: text), targetLabel: nil, appName: "Terminale", reason: "app sensibile")
        let task = Task { @MainActor in await model.request(request) }
        _ = await eventually { model.prompt != nil }
        return task
    }

    /// A wheel/trackpad event over the box, read from its CGEvent like a key event (kind `.other`).
    private func wheel(stateID: Int64? = 1, sourcePID: Int64? = 0, userData: Int64? = 0) -> ApprovalKeyEvent {
        ApprovalKeyEvent(
            kind: .other, keyCode: 0, command: false, shift: false, option: false, control: false, isRepeat: false,
            sourceStateID: stateID, sourcePID: sourcePID, sourceUserData: userData, timestamp: nil
        )
    }

    @Test("The ceiling stays under Kit's 120 s backstop")
    func constants() {
        #expect(ApprovalModel.timeout == 30)
        #expect(ApprovalModel.maxReadingTime == 110)
        #expect(ApprovalModel.maxReadingTime < 120)
    }

    @Test("A trusted ↓ restarts the 30 s: the visible deadline moves and the timeout follows it")
    func trustedKeyRestarts() async {
        let (model, scheduler) = make()
        let start = scheduler.now
        let task = await begin(model)
        model.typedTextOverflows(true)
        #expect(model.deadline == start.addingTimeInterval(30))
        scheduler.advance(by: 20)
        _ = model.handleKey(.key(125))
        #expect(model.deadline == start.addingTimeInterval(50))
        scheduler.advance(by: 29)
        #expect(model.prompt != nil)                          // past the original 30 s, still up
        scheduler.advance(by: 1)
        #expect(model.prompt == nil)
        model.denyPending()                                  // no-op once answered; never hangs on failure
        #expect(await task.value == false)
    }

    @Test("Page Down, End and a trusted wheel event restart it too")
    func otherTrustedScrolls() async {
        let (model, scheduler) = make()
        let start = scheduler.now
        let task = await begin(model)
        model.typedTextOverflows(true)
        scheduler.advance(by: 10)
        _ = model.handleKey(.key(121))
        #expect(model.deadline == start.addingTimeInterval(40))
        scheduler.advance(by: 10)
        _ = model.handleKey(.key(119))
        #expect(model.deadline == start.addingTimeInterval(50))
        scheduler.advance(by: 10)
        model.userScrolledTypedText(wheel())
        #expect(model.deadline == start.addingTimeInterval(60))
        model.denyPending()
        _ = await task.value
    }

    @Test("Scrolls OnlySky (or any process) posted, unreadable ones and auto-repeats do not restart it")
    func untrustedScrollsDoNot() async {
        let (model, scheduler) = make()
        let start = scheduler.now
        let task = await begin(model)
        model.typedTextOverflows(true)
        scheduler.advance(by: 20)
        _ = model.handleKey(.key(125, sourcePID: 4242))
        _ = model.handleKey(.key(121, userData: SyntheticEventMarker.userData))
        _ = model.handleKey(.key(119, stateID: nil))
        _ = model.handleKey(.key(125, isRepeat: true))
        model.userScrolledTypedText(wheel(sourcePID: 4242))
        model.userScrolledTypedText(wheel(userData: SyntheticEventMarker.userData))
        model.userScrolledTypedText(wheel(stateID: 0))
        model.userScrolledTypedText(wheel(stateID: nil, sourcePID: nil, userData: nil))
        #expect(model.deadline == start.addingTimeInterval(30))
        scheduler.advance(by: 10)
        #expect(model.prompt == nil)                          // denied at the plain 30 s
        model.denyPending()                                  // no-op once answered; never hangs on failure
        #expect(await task.value == false)
    }

    @Test("Never past 110 s from the panel's appearance; the visible deadline is the smaller of the two")
    func ceiling() async {
        let (model, scheduler) = make()
        let start = scheduler.now
        let task = await begin(model)
        model.typedTextOverflows(true)
        for (at, expected) in [(25.0, 55.0), (50, 80), (75, 105), (100, 110), (105, 110)] {
            scheduler.advance(by: at - scheduler.now.timeIntervalSince(start))
            _ = model.handleKey(.key(125))
            #expect(model.deadline == start.addingTimeInterval(expected), "scroll at \(at) s")
        }
        scheduler.advance(by: 4.9)
        #expect(model.prompt != nil)
        scheduler.advance(by: 0.1)                            // 110 s after it appeared
        #expect(model.prompt == nil)
        model.denyPending()                                  // no-op once answered; never hangs on failure
        #expect(await task.value == false)
    }

    @Test("A text that fits keeps the plain 30 s, scrolls or not")
    func fitsUnchanged() async {
        let (model, scheduler) = make()
        let start = scheduler.now
        let task = await begin(model, text: "ls -la")
        model.typedTextOverflows(false)
        scheduler.advance(by: 20)
        _ = model.handleKey(.key(125))
        model.userScrolledTypedText(wheel())
        #expect(model.deadline == start.addingTimeInterval(30))
        scheduler.advance(by: 10)
        #expect(model.prompt == nil)
        model.denyPending()                                  // no-op once answered; never hangs on failure
        #expect(await task.value == false)
    }

    @Test("Other actions keep the plain 30 s; the deadline goes with the panel")
    func otherActions() async {
        let (model, scheduler) = make()
        let start = scheduler.now
        let task = Task { @MainActor in await model.request(Sample.request) }
        _ = await eventually { model.prompt != nil }
        #expect(model.deadline == start.addingTimeInterval(30))
        #expect(model.deadline == model.prompt?.deadline)
        scheduler.advance(by: 20)
        _ = model.handleKey(.key(125))
        model.userScrolledTypedText(wheel())
        #expect(model.deadline == start.addingTimeInterval(30))
        scheduler.advance(by: 10)
        model.denyPending()                                  // no-op once answered; never hangs on failure
        #expect(await task.value == false)
        #expect(model.deadline == nil)
    }

    @Test("Approval still works after restarts; the next request starts from a fresh 30 s")
    func approvalAndNextRequest() async {
        let (model, scheduler) = make()
        var task = await begin(model)
        model.typedTextOverflows(true)
        scheduler.advance(by: 25)
        _ = model.handleKey(.key(119))
        model.typedTextScrolledToEnd()
        scheduler.advance(by: 20)                             // 45 s: past the original deadline
        #expect(model.click(at: scheduler.uptime))
        model.denyPending()
        #expect(await task.value == true)

        let second = scheduler.now
        task = await begin(model)
        #expect(model.deadline == second.addingTimeInterval(30))
        // Nothing measured yet for this panel: the previous text's overflow does not carry over.
        scheduler.advance(by: 20)
        _ = model.handleKey(.key(125))
        #expect(model.deadline == second.addingTimeInterval(30))
        model.denyPending()
        _ = await task.value
    }
}
