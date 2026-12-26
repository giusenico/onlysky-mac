import AppKit
import CoreGraphics
import Foundation
import OnlySkyPlatform
import Testing
@testable import OnlySkyAppCore

/// OnlySky's own UI (status menu, command field, settings, onboarding) never accepts OnlySky's own
/// synthetic input. CGEvents are constructed here and inspected, never posted.
@Suite("Self-input guard: OnlySky's UI refuses OnlySky's own events")
struct SelfInputGuardTests {
    static let ownPID: Int64 = 4242
    static let user = InputOrigin(sourcePID: 0, sourceUserData: 0)

    private func verdict(_ origin: InputOrigin?, _ sensitivity: InputSensitivity) -> SelfInputVerdict {
        SelfInputGuard.verdict(origin, sensitivity: sensitivity, ownPID: Self.ownPID)
    }

    @Test("An event carrying OnlySky's synthetic marker is refused, guarded or not")
    func markedRefused() {
        let marked = InputOrigin(sourcePID: 0, sourceUserData: SyntheticEventMarker.userData)
        #expect(verdict(marked, .guarded) == .synthetic)
        #expect(verdict(marked, .standard) == .synthetic)
        #expect(!verdict(marked, .standard).isAccepted)
    }

    @Test("An event posted by OnlySky's own process is refused, guarded or not")
    func ownProcessRefused() {
        let own = InputOrigin(sourcePID: Self.ownPID, sourceUserData: 0)
        #expect(verdict(own, .guarded) == .ownProcess)
        #expect(verdict(own, .standard) == .ownProcess)
    }

    @Test("An ordinary user event is accepted, and so is another program's (the menu stays usable with any input device)")
    func userAccepted() {
        #expect(verdict(Self.user, .guarded) == .accepted)
        #expect(verdict(Self.user, .standard) == .accepted)
        #expect(verdict(InputOrigin(sourcePID: 321, sourceUserData: 7), .guarded).isAccepted)
    }

    @Test("The icon in the menu bar: macOS makes the event of a press on it inside OnlySky, so its pid is no reason to refuse the owner")
    func iconPress() throws {
        let event = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 100, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        )?.cgEvent)
        let made = InputOrigin(cgEvent: event), pid = Int64(getpid()), icon = CGRect(x: 1000, y: 5, width: 37, height: 22)
        #expect(made.sourcePID == pid)
        func verdict(_ origin: InputOrigin?, _ press: OwnPress?, icon: CGRect? = icon) -> SelfInputVerdict {
            SelfInputGuard.iconVerdict(origin, icon: icon, lastOwnPress: press, now: 100)
        }
        #expect(verdict(made, nil) == .accepted)
        #expect(verdict(nil, nil) == .accepted)
        // OnlySky pressed there a moment ago: that press is this one.
        let onIcon = CGPoint(x: 1010, y: 12)
        #expect(verdict(made, OwnPress(point: onIcon, at: 99.8)) == .ownProcess)
        #expect(verdict(nil, OwnPress(point: onIcon, at: 99.8)) == .ownProcess)
        #expect(verdict(made, OwnPress(point: onIcon, at: 90)) == .accepted)
        // It is at work elsewhere while the owner clicks the icon.
        #expect(verdict(made, OwnPress(point: CGPoint(x: 400, y: 500), at: 99.8)) == .accepted)
        // No telling where the icon is.
        #expect(verdict(made, OwnPress(point: CGPoint(x: 400, y: 500), at: 99.8), icon: nil) == .ownProcess)
        #expect(verdict(InputOrigin(sourcePID: 0, sourceUserData: SyntheticEventMarker.userData), nil) == .synthetic)
    }

    @Test("No readable event: refused for guarded actions, accepted for standard ones")
    func unreadable() {
        #expect(verdict(nil, .guarded) == .unreadable)
        #expect(verdict(nil, .standard) == .accepted)
    }

    @Test("Read from a CGEvent: own pid as constructed here → refused; pid 0 → accepted; marked → refused")
    func fromCGEvent() throws {
        let event = try #require(CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: 36, keyDown: true))
        let pid = Int64(getpid())
        #expect(InputOrigin(cgEvent: event).sourcePID == pid)
        #expect(SelfInputGuard.verdict(InputOrigin(cgEvent: event), sensitivity: .standard, ownPID: pid) == .ownProcess)
        event.setIntegerValueField(.eventSourceUnixProcessID, value: 0)
        #expect(SelfInputGuard.verdict(InputOrigin(cgEvent: event), sensitivity: .guarded, ownPID: pid) == .accepted)
        event.setIntegerValueField(.eventSourceUserData, value: SyntheticEventMarker.userData)
        #expect(SelfInputGuard.verdict(InputOrigin(cgEvent: event), sensitivity: .guarded, ownPID: pid) == .synthetic)
    }

    @Test("Status menu: submit, Ferma tutto, both mode items, Ascolto continuo, Ascolta solo me, Avvisi, Impostazioni… and Esci are guarded; the rest is standard")
    func menuSensitivity() {
        let guarded: Set<StatusMenuAction> = [.submit, .stop, .chooseDryRun, .chooseAct, .settings, .quit, .continuousListening, .onlyOwner, .removeAlert, .board, .stopTask, .apiKey]
        for action in StatusMenuAction.allCases {
            #expect(action.sensitivity == (guarded.contains(action) ? .guarded : .standard), "\(action)")
        }
        #expect(StatusMenuAction.quit.sensitivity == .guarded)
        #expect(StatusMenuAction.open.sensitivity == .standard)
    }
}

@Suite("Command field: text typed by OnlySky taints the field")
struct CommandFieldGuardTests {
    static let ownPID: Int64 = 4242
    static let user = InputOrigin(sourcePID: 0, sourceUserData: 0)
    static let marked = InputOrigin(sourcePID: 0, sourceUserData: SyntheticEventMarker.userData)
    static let own = InputOrigin(sourcePID: ownPID, sourceUserData: 0)

    @Test("A user's typing and Return submit")
    func userSubmits() {
        var field = CommandFieldGuard()
        field.textChanged(Self.user, ownPID: Self.ownPID)
        #expect(!field.isTainted)
        #expect(field.submit(Self.user, ownPID: Self.ownPID) == .accepted)
    }

    @Test("A Return posted by OnlySky, or with no readable event, never submits")
    func syntheticReturnRefused() {
        var field = CommandFieldGuard()
        #expect(field.submit(Self.marked, ownPID: Self.ownPID) == .synthetic)
        #expect(field.submit(Self.own, ownPID: Self.ownPID) == .ownProcess)
        #expect(field.submit(nil, ownPID: Self.ownPID) == .unreadable)
    }

    @Test("Text typed by OnlySky taints the field: even the user's Return is then refused, and the taint is cleared")
    func taintedText() {
        var field = CommandFieldGuard()
        field.textChanged(Self.user, ownPID: Self.ownPID)
        field.textChanged(Self.marked, ownPID: Self.ownPID)
        field.textChanged(Self.user, ownPID: Self.ownPID)   // later user typing does not clean it
        #expect(field.isTainted)
        #expect(field.submit(Self.user, ownPID: Self.ownPID) == .synthetic)
        #expect(!field.isTainted)   // the refused text is thrown away with the taint
        field.textChanged(Self.own, ownPID: Self.ownPID)
        #expect(field.isTainted)
        field.reset()
        #expect(!field.isTainted)
    }

    @Test("An edit with no readable event (dictation, input methods) does not taint")
    func unreadableEditDoesNotTaint() {
        var field = CommandFieldGuard()
        field.textChanged(nil, ownPID: Self.ownPID)
        #expect(!field.isTainted)
        #expect(field.submit(Self.user, ownPID: Self.ownPID) == .accepted)
    }
}

@Suite("Hiding OnlySky when its last window closes")
struct AppHidingTests {
    @Test("Hide only when OnlySky is active, no other window is open and no approval is pending")
    func shouldHide() {
        #expect(AppHiding.shouldHide(otherWindowOpen: false, appActive: true, approvalPending: false))
        #expect(!AppHiding.shouldHide(otherWindowOpen: true, appActive: true, approvalPending: false))
        #expect(!AppHiding.shouldHide(otherWindowOpen: false, appActive: false, approvalPending: false))
        #expect(!AppHiding.shouldHide(otherWindowOpen: false, appActive: true, approvalPending: true))
    }
}

@Suite("Command field hints: a refused Return says why")
@MainActor
struct CommandFieldModelTests {
    static let ownPID: Int64 = 4242
    static let user = InputOrigin(sourcePID: 0, sourceUserData: 0)
    static let marked = InputOrigin(sourcePID: 0, sourceUserData: SyntheticEventMarker.userData)

    private func makeModel() -> (CommandFieldModel, ManualScheduler) {
        let scheduler = ManualScheduler()
        return (CommandFieldModel(scheduler: scheduler, ownPID: Self.ownPID), scheduler)
    }

    @Test("Texts and duration")
    func texts() {
        #expect(CommandFieldModel.taintedTextHint == "Comando non inviato: il testo non risulta digitato da te")
        #expect(CommandFieldModel.refusedKeyHint == "Comando non inviato: tasto non riconosciuto come tuo")
        #expect(CommandFieldModel.hintDuration == 4)
    }

    @Test("Tainted text: not sent, the hint says the text was not typed by the user, then goes away")
    func taintedHint() {
        let (model, scheduler) = makeModel()
        model.textChanged(Self.marked)
        #expect(!model.submit(text: "apri Mail", origin: Self.user))
        #expect(model.hint == CommandFieldModel.taintedTextHint)
        scheduler.advance(by: CommandFieldModel.hintDuration - 0.1)
        #expect(model.hint != nil)
        scheduler.advance(by: 0.1)
        #expect(model.hint == nil)
    }

    @Test("A Return that is not the user's (marked, OnlySky's pid, unreadable): not sent, «tasto non riconosciuto»")
    func refusedKeyHint() {
        let (model, _) = makeModel()
        #expect(!model.submit(text: "apri Mail", origin: Self.marked))
        #expect(model.hint == CommandFieldModel.refusedKeyHint)
        #expect(!model.submit(text: "apri Mail", origin: InputOrigin(sourcePID: Self.ownPID, sourceUserData: 0)))
        #expect(model.hint == CommandFieldModel.refusedKeyHint)
        #expect(!model.submit(text: "apri Mail", origin: nil))
        #expect(model.hint == CommandFieldModel.refusedKeyHint)
    }

    @Test("A genuine submit is sent and clears any hint; an empty field sends nothing and shows nothing")
    func acceptedAndEmpty() {
        let (model, scheduler) = makeModel()
        _ = model.submit(text: "x", origin: Self.marked)
        #expect(model.submit(text: "scorri giù", origin: Self.user))
        #expect(model.hint == nil)
        #expect(!model.submit(text: "", origin: Self.marked))
        #expect(model.hint == nil)
        scheduler.advance(by: 10)
        #expect(model.hint == nil)
    }

    @Test("A new hint restarts its timer; reset (menu opened or closed) clears hint and taint")
    func timerAndReset() {
        let (model, scheduler) = makeModel()
        _ = model.submit(text: "a", origin: Self.marked)
        scheduler.advance(by: 3)
        model.textChanged(Self.marked)
        _ = model.submit(text: "b", origin: Self.user)
        scheduler.advance(by: 3)
        #expect(model.hint == CommandFieldModel.taintedTextHint)   // the first timer did not clear the second hint
        model.textChanged(Self.marked)
        model.reset()
        #expect(model.hint == nil)
        #expect(model.submit(text: "c", origin: Self.user))
    }
}
