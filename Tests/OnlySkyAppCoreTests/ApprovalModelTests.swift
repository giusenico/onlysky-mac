// The approval panel's logic: only a real click on its button (from the HID system, no process behind it, no marker,
// begun after the arming delay, released on it) approves; Esc denies, no other key answers, no answer in time → unanswered, and the panel is dismissed before
// `request` returns.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform
import Testing
@testable import OnlySkyAppCore

@Suite("Approval key classification (allowlist, fails closed)")
struct ApprovalKeyTests {
    private func classify(_ event: ApprovalKeyEvent) -> ApprovalKeyCommand {
        ApprovalKeyClassifier.classify(event)
    }

    @Test("No key approves: ⌘↩ and ⌘Enter do nothing any more")
    func noKeyApproves() {
        #expect(classify(.commandReturn) == .ignore)
        #expect(classify(.key(76, command: true)) == .ignore)
    }

    @Test("Esc denies, with or without modifiers")
    func escapeDenies() {
        #expect(classify(.escape) == .deny)
        #expect(classify(.key(53, command: true)) == .deny)
    }

    @Test("Plain Return, Enter, Space, Tab and ⌘ with other modifiers do nothing")
    func othersIgnored() {
        #expect(classify(.plainReturn) == .ignore)
        #expect(classify(.key(76)) == .ignore)
        #expect(classify(.key(49)) == .ignore)
        #expect(classify(.key(48)) == .ignore)
        #expect(classify(.key(36, command: true, shift: true)) == .ignore)
        #expect(classify(.key(36, command: true, option: true)) == .ignore)
        #expect(classify(.key(36, command: true, control: true)) == .ignore)
        #expect(classify(.key(1, command: true)) == .ignore)
    }

    @Test("Only events from the HID system state count: combined-session and private-state sources are ignored")
    func onlyHIDSystemState() {
        #expect(ApprovalKeyClassifier.hidSystemStateID == 1)
        #expect(classify(.key(36, command: true, stateID: Int64(CGEventSourceStateID.combinedSessionState.rawValue))) == .ignore)
        #expect(classify(.key(36, command: true, stateID: Int64(CGEventSourceStateID.privateState.rawValue))) == .ignore)
        #expect(classify(.key(53, stateID: 278_722_862)) == .ignore)
    }

    @Test("Any process behind the event (another app, a script, OnlySky itself) → ignored")
    func anyProcessIgnored() {
        #expect(classify(.key(36, command: true, sourcePID: 4242)) == .ignore)
        #expect(classify(.key(36, command: true, sourcePID: 1)) == .ignore)
        #expect(classify(.key(53, sourcePID: 77)) == .ignore)
    }

    @Test("Events carrying OnlySky's synthetic marker are ignored, approve and deny alike")
    func syntheticMarkerIgnored() {
        let marker = SyntheticEventMarker.userData
        #expect(classify(.key(36, command: true, userData: marker)) == .ignore)
        #expect(classify(.key(53, userData: marker)) == .ignore)
    }

    @Test("The marker is Platform's public one (ASCII \"ONLYSKY\"), the value SystemActor writes")
    func markerValue() {
        #expect(SyntheticEventMarker.userData == 0x4F_4E4C_5953_4B59)
    }

    @Test("Unreadable origin (no state, no pid, no user data) and key repeats are ignored")
    func unreadableAndRepeatsIgnored() {
        #expect(classify(.key(36, command: true, stateID: nil)) == .ignore)
        #expect(classify(.key(36, command: true, sourcePID: nil)) == .ignore)
        #expect(classify(.key(36, command: true, userData: nil)) == .ignore)
        #expect(classify(.key(53, stateID: nil)) == .ignore)
        #expect(classify(.key(36, command: true, isRepeat: true)) == .ignore)
        #expect(classify(.key(53, isRepeat: true)) == .ignore)
    }

    @Test("flagsChanged and other event kinds never answer")
    func otherKindsIgnored() {
        #expect(classify(.flags(command: false)) == .ignore)
        var other = ApprovalKeyEvent.commandReturn
        other.kind = .other
        #expect(classify(other) == .ignore)
    }
}

/// CGEvents are constructed here and inspected, never posted.
@Suite("Approval key events from CGEvents")
struct ApprovalCGEventTests {
    private func keyEvent(_ stateID: CGEventSourceStateID, keyCode: CGKeyCode = 36, command: Bool = true) -> CGEvent {
        let event = CGEvent(keyboardEventSource: CGEventSource(stateID: stateID), virtualKey: keyCode, keyDown: true)!
        // Set explicitly: a key-down built for ⌘ itself (key code 55) comes with the ⌘ flag already on.
        event.flags = command ? .maskCommand : []
        return event
    }

    /// What a key pressed on the keyboard carries: HID system state, no process.
    private func hardwareLike(keyCode: CGKeyCode = 36, command: Bool = true) -> CGEvent {
        let event = keyEvent(.hidSystemState, keyCode: keyCode, command: command)
        event.setIntegerValueField(.eventSourceUnixProcessID, value: 0)
        return event
    }

    @Test("Fields are read from the CGEvent: key code, modifiers, repeat, source state, pid, user data, timestamp")
    func mapping() {
        let event = hardwareLike()
        event.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        let key = ApprovalKeyEvent(cgEvent: event, timestamp: 12.5)
        #expect(key.kind == .keyDown)
        #expect(key.keyCode == 36)
        #expect(key.command && !key.shift && !key.option && !key.control)
        #expect(key.isRepeat)
        #expect(key.sourceStateID == 1)
        #expect(key.sourcePID == 0)
        #expect(key.sourceUserData == 0)
        #expect(key.timestamp == 12.5)
    }

    @Test("A HID-state Esc or click with no process behind it is accepted")
    func hidAccepted() {
        let click = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: .leftMouseUp, mouseCursorPosition: .zero, mouseButton: .left)!
        #expect(!ApprovalKeyClassifier.isTrusted(ApprovalKeyEvent(cgEvent: click, timestamp: 1)))   // this process's own pid
        click.setIntegerValueField(.eventSourceUnixProcessID, value: 0)
        #expect(ApprovalKeyClassifier.isTrusted(ApprovalKeyEvent(cgEvent: click, timestamp: 1)))
        #expect(ApprovalKeyClassifier.classify(ApprovalKeyEvent(cgEvent: hardwareLike(keyCode: 53, command: false), timestamp: 1)) == .deny)
    }

    @Test("Built from a combined-session or private-state source → rejected")
    func otherSourcesRejected() {
        for state in [CGEventSourceStateID.combinedSessionState, .privateState] {
            let event = keyEvent(state)
            event.setIntegerValueField(.eventSourceUnixProcessID, value: 0)
            #expect(ApprovalKeyClassifier.classify(ApprovalKeyEvent(cgEvent: event, timestamp: 1)) == .ignore, "\(state)")
        }
    }

    @Test("A marked event is rejected")
    func markedRejected() {
        let event = hardwareLike()
        event.setIntegerValueField(.eventSourceUserData, value: SyntheticEventMarker.userData)
        #expect(ApprovalKeyClassifier.classify(ApprovalKeyEvent(cgEvent: event, timestamp: 1)) == .ignore)
    }

    @Test("A non-zero source pid is rejected (as constructed here: this test process's own pid)")
    func pidRejected() {
        let event = keyEvent(.hidSystemState)
        #expect(event.getIntegerValueField(.eventSourceUnixProcessID) != 0)
        #expect(ApprovalKeyClassifier.classify(ApprovalKeyEvent(cgEvent: event, timestamp: 1)) == .ignore)
        event.setIntegerValueField(.eventSourceUnixProcessID, value: 321)
        #expect(ApprovalKeyClassifier.classify(ApprovalKeyEvent(cgEvent: event, timestamp: 1)) == .ignore)
    }

    @Test("A flagsChanged CGEvent maps to a flags event")
    func flagsChanged() {
        let event = hardwareLike(keyCode: 55, command: false)
        event.type = .flagsChanged
        let key = ApprovalKeyEvent(cgEvent: event, timestamp: 1)
        #expect(key.kind == .flagsChanged)
        #expect(!key.command)
    }
}

@Suite("Approval model")
@MainActor
struct ApprovalModelTests {
    private func makeModel() -> (ApprovalModel, ManualScheduler, FakePresenter) {
        let scheduler = ManualScheduler()
        let presenter = FakePresenter()
        let model = ApprovalModel(scheduler: scheduler, uptime: { scheduler.uptime })
        model.presenter = presenter
        return (model, scheduler, presenter)
    }

    /// Starts a request and waits until the panel is shown. The task logs "returned" right after `request`.
    private func begin(_ model: ApprovalModel, _ presenter: FakePresenter, _ request: ConfirmationRequest = Sample.request) async -> Task<ConfirmationReply, Never> {
        let task = Task { @MainActor in
            let approved = await model.request(request)
            presenter.log.append("returned")
            return approved
        }
        _ = await eventually { model.prompt != nil }
        return task
    }

    @Test("A click on the button approves; the panel is dismissed before request returns")
    func approveOnClick() async {
        let (model, scheduler, presenter) = makeModel()
        let task = await begin(model, presenter)
        scheduler.advance(by: ApprovalModel.armingDelay)
        #expect(model.click(at: scheduler.uptime))
        // Synchronously, before any other task runs: already dismissed (not queued for later).
        #expect(presenter.log == ["present", "dismiss"])
        #expect(await task.value == .approved)
        #expect(presenter.log == ["present", "dismiss", "returned"])
        #expect(model.prompt == nil)
        #expect(!model.isPending)
    }

    @Test("Esc denies at once (no arming delay for denial)")
    func denyOnEscape() async {
        let (model, _, presenter) = makeModel()
        let task = await begin(model, presenter)
        #expect(model.handleKey(.escape))
        #expect(presenter.log == ["present", "dismiss"])
        #expect(await task.value == .denied)
        #expect(presenter.log == ["present", "dismiss", "returned"])
    }

    @Test("Return and ⌘↩ do nothing: the request stays pending")
    func plainReturnIgnored() async {
        let (model, scheduler, presenter) = makeModel()
        let task = await begin(model, presenter)
        scheduler.advance(by: 1)
        #expect(!model.handleKey(.plainReturn.at(scheduler.uptime)))
        #expect(!model.handleKey(.key(36, command: true).at(scheduler.uptime)))
        #expect(model.prompt != nil)
        #expect(presenter.log == ["present"])
        _ = model.handleKey(.escape)
        #expect(await task.value == .denied)
    }

    @Test("Synthetic or scripted clicks and Esc are ignored (marker, other process, private source)")
    func syntheticIgnored() async {
        let (model, scheduler, presenter) = makeModel()
        let task = await begin(model, presenter)
        scheduler.advance(by: 1)
        let now = scheduler.uptime
        #expect(!model.click(at: now, .click(userData: SyntheticEventMarker.userData)))
        #expect(!model.handleKey(.key(53, userData: SyntheticEventMarker.userData)))
        #expect(!model.click(at: now, .click(sourcePID: 999)))
        #expect(!model.click(at: now, .click(stateID: Int64(CGEventSourceStateID.combinedSessionState.rawValue))))
        #expect(!model.click(at: now, .click(stateID: nil)))
        #expect(model.prompt != nil)
        #expect(presenter.log == ["present"])
        model.click(at: now)
        #expect(await task.value == .approved)
    }

    @Test("Arming is measured on the event's own timestamp: 0.7 s after the panel appeared")
    func armingDelay() async {
        let (model, scheduler, presenter) = makeModel()
        #expect(ApprovalModel.armingDelay == 0.7)
        let shownAt = scheduler.uptime
        let task = await begin(model, presenter)
        // Delivered late (the main thread was busy) but pressed too early: still ignored.
        scheduler.advance(by: 2)
        #expect(!model.click(at: shownAt + 0.69))
        // Pressed before the panel appeared (queued key-down): ignored.
        #expect(!model.click(at: shownAt - 1))
        #expect(model.prompt != nil)
        #expect(model.click(at: shownAt + 0.7))
        #expect(await task.value == .approved)
    }

    @Test("A click without a timestamp never approves (fails closed); Esc still denies")
    func noTimestamp() async {
        let (model, scheduler, presenter) = makeModel()
        let task = await begin(model, presenter)
        scheduler.advance(by: 5)
        #expect(!model.click(at: nil))
        #expect(model.handleKey(.escape))
        #expect(await task.value == .denied)
    }

    @Test("The button counts only pressed and released on it; it shows when it counts")
    func pressAndRelease() async {
        let (model, scheduler, presenter) = makeModel()
        let task = await begin(model, presenter)
        // Pressed too early, released later: ignored.
        model.buttonPressed(.click().at(scheduler.uptime))
        #expect(!model.isArmed)
        scheduler.advance(by: 1)
        #expect(model.isArmed)
        #expect(!model.buttonReleased(.click().at(scheduler.uptime), inside: true))
        // Released without a press, or outside; released by another program.
        #expect(!model.buttonReleased(.click().at(scheduler.uptime), inside: true))
        model.buttonPressed(.click().at(scheduler.uptime))
        #expect(!model.buttonReleased(.click().at(scheduler.uptime), inside: false))
        model.buttonPressed(.click().at(scheduler.uptime))
        #expect(!model.buttonReleased(.click(sourcePID: 7).at(scheduler.uptime), inside: true))
        #expect(model.prompt != nil)
        #expect(model.click(at: scheduler.uptime))
        #expect(await task.value == .approved)
        #expect(!model.isArmed)
    }

    @Test("No answer in time → «unanswered», panel dismissed (injected clock)")
    func timeoutDenies() async {
        let (model, scheduler, presenter) = makeModel()
        let task = await begin(model, presenter)
        scheduler.advance(by: ApprovalModel.timeout)
        #expect(presenter.log == ["present", "dismiss"])
        #expect(await task.value == .unanswered)
        #expect(presenter.log == ["present", "dismiss", "returned"])
    }

    @Test("A second request while one is pending is denied at once; the first stays on screen")
    func secondRequestDenied() async {
        let (model, scheduler, presenter) = makeModel()
        let first = await begin(model, presenter)
        let second = await model.request(Sample.other)
        #expect(second == .denied)
        #expect(presenter.presented.count == 1)
        #expect(model.prompt?.request == Sample.request)
        scheduler.advance(by: 1)
        model.click(at: scheduler.uptime)
        #expect(await first.value == .approved)
    }

    @Test("After one request resolves, the next one is shown normally")
    func sequentialRequests() async {
        let (model, scheduler, presenter) = makeModel()
        let first = await begin(model, presenter)
        _ = model.handleKey(.escape)
        #expect(await first.value == .denied)
        let second = await begin(model, presenter, Sample.other)
        scheduler.advance(by: 1)
        model.click(at: scheduler.uptime)
        #expect(await second.value == .approved)
        #expect(presenter.presented.map(\.request) == [Sample.request, Sample.other])
    }

    @Test("Cancelling the waiting task (the turn was stopped) denies and dismisses the panel")
    func cancellationDenies() async {
        let (model, _, presenter) = makeModel()
        let task = await begin(model, presenter)
        task.cancel()
        #expect(await task.value == .denied)
        _ = await eventually { model.prompt == nil }
        #expect(model.prompt == nil)
        #expect(presenter.log.first == "present")
        #expect(presenter.log.contains("dismiss"))
    }

    @Test("denyPending() answers 'denied' and dismisses at once; no continuation is left")
    func denyPending() async {
        let (model, _, presenter) = makeModel()
        let task = await begin(model, presenter)
        model.denyPending()
        #expect(presenter.log == ["present", "dismiss"])
        #expect(!model.isPending)
        #expect(await task.value == .denied)
        model.denyPending()   // nothing pending: no-op
        #expect(presenter.log == ["present", "dismiss", "returned"])
    }

    @Test("Keys with no pending request do nothing")
    func keysWithoutRequest() {
        let (model, scheduler, presenter) = makeModel()
        scheduler.advance(by: 1)
        #expect(!model.click(at: scheduler.uptime))
        #expect(!model.handleKey(.escape))
        #expect(presenter.log.isEmpty)
    }

    @Test("Late timer after an answer changes nothing")
    func lateTimerHarmless() async {
        let (model, scheduler, presenter) = makeModel()
        let first = await begin(model, presenter)
        _ = model.handleKey(.escape)
        _ = await first.value
        let second = await begin(model, presenter, Sample.other)
        scheduler.advance(by: ApprovalModel.timeout - 1)   // the first's timer (if any) would be past its end
        #expect(model.prompt?.request == Sample.other)
        _ = model.handleKey(.escape)
        _ = await second.value
    }

    @Test("Panel not key → «Clicca qui per usare Esc» until it becomes key; cleared when answered")
    func focusHint() async {
        let (model, _, presenter) = makeModel()
        #expect(!model.needsClickToFocus)
        let task = await begin(model, presenter)
        model.panelKeyStatusChanged(isKey: false)
        #expect(model.needsClickToFocus)
        #expect(ApprovalModel.clickToFocusText == "Clicca qui per usare Esc")
        model.panelKeyStatusChanged(isKey: true)
        #expect(!model.needsClickToFocus)
        model.panelKeyStatusChanged(isKey: false)
        _ = model.handleKey(.escape)
        #expect(!model.needsClickToFocus)
        _ = await task.value
    }

    @Test("A click or Esc that fails the trust check shows «… non accettato…» and reports state, pid and marker")
    func untrustedNotice() async {
        let (model, scheduler, presenter) = makeModel()
        var reports: [ApprovalKeyDiagnostic] = []
        model.onUntrustedKey = { reports.append($0) }
        let task = await begin(model, presenter)
        scheduler.advance(by: 1)
        #expect(model.untrustedNotice == nil)
        #expect(ApprovalModel.untrustedKeyText == "Tasto non accettato: l'input non risulta dalla tastiera fisica")

        let combined = Int64(CGEventSourceStateID.combinedSessionState.rawValue)
        #expect(!model.click(at: scheduler.uptime, .click(stateID: combined)))
        #expect(model.untrustedNotice == "Clic non accettato: non risulta dal mouse o dal trackpad")
        #expect(model.prompt != nil)
        #expect(reports.last == ApprovalKeyDiagnostic(keyCode: 0, sourceStateID: combined, sourcePID: 0, markerMatched: false))

        #expect(!model.handleKey(.key(53, sourcePID: 901, userData: SyntheticEventMarker.userData)))
        #expect(reports.last == ApprovalKeyDiagnostic(keyCode: 53, sourceStateID: 1, sourcePID: 901, markerMatched: true))
        #expect(!model.handleKey(.key(53, stateID: nil, sourcePID: nil, userData: nil)))
        #expect(reports.last == ApprovalKeyDiagnostic(keyCode: 53, sourceStateID: nil, sourcePID: nil, markerMatched: false))
        #expect(reports.count == 3 && model.untrustedNotice == ApprovalModel.untrustedKeyText)

        // A trusted Esc still answers, and the notice goes with the request.
        #expect(model.handleKey(.escape))
        #expect(model.untrustedNotice == nil)
        #expect(await task.value == .denied)
    }

    @Test("No notice for keys that would not answer anyway, for auto-repeats, or for a trusted click still arming")
    func noUntrustedNoticeOtherwise() async {
        let (model, scheduler, presenter) = makeModel()
        var reports = 0
        model.onUntrustedKey = { _ in reports += 1 }
        let task = await begin(model, presenter)
        #expect(!model.handleKey(.key(36, sourcePID: 55)))                         // plain Return
        #expect(!model.handleKey(.key(0, command: true, sourcePID: 55)))           // ⌘A
        #expect(!model.handleKey(.key(53, isRepeat: true)))                         // held Esc
        #expect(!model.handleKey(.flags(command: false, sourcePID: 55)))            // modifier change
        #expect(!model.click(at: scheduler.uptime))              // trusted, not armed yet
        #expect(!(model.untrustedNotice != nil))
        #expect(reports == 0)
        _ = model.handleKey(.escape)
        _ = await task.value
    }

    @Test("onFinished runs once per request, after the panel is dismissed, whatever the outcome")
    func finishedAfterDismiss() async {
        let (model, scheduler, presenter) = makeModel()
        model.onFinished = { presenter.log.append("finished") }
        var task = await begin(model, presenter)
        scheduler.advance(by: 1)
        model.click(at: scheduler.uptime)
        #expect(await task.value == .approved)
        #expect(presenter.log == ["present", "dismiss", "finished", "returned"])

        presenter.log = []
        task = await begin(model, presenter)
        scheduler.advance(by: ApprovalModel.timeout)
        #expect(await task.value == .unanswered)
        #expect(presenter.log == ["present", "dismiss", "finished", "returned"])

        presenter.log = []
        task = await begin(model, presenter)
        model.denyPending()
        #expect(await task.value == .denied)
        #expect(presenter.log == ["present", "dismiss", "finished", "returned"])
    }

    @Test("The notice does not carry over to the next request")
    func untrustedNoticeResets() async {
        let (model, _, presenter) = makeModel()
        let first = await begin(model, presenter)
        _ = model.handleKey(.key(53, sourcePID: 77))
        #expect((model.untrustedNotice != nil))
        _ = model.handleKey(.escape)
        _ = await first.value
        let second = await begin(model, presenter, Sample.other)
        #expect(!(model.untrustedNotice != nil))
        _ = model.handleKey(.escape)
        _ = await second.value
    }
}

@Suite("Approval prompt texts")
struct ApprovalPromptTests {
    @Test("Action in plain Italian, target label, app name (its own row) and the gate's reason")
    func texts() {
        let prompt = ApprovalPrompt(id: 1, request: Sample.request, deadline: Date())
        #expect(prompt.actionText == "Premere «Invia»")
        // The title names it already.
        #expect(prompt.targetText == nil)
        #expect(prompt.appName == "Mail")
        #expect(prompt.reasonText == "Motivo: l'etichetta contiene «invia»")
    }

    @Test("Keys pressed in something: the title is only the keys, so where they go has a line; quoted like the rest")
    func chordInField() {
        func text(_ label: String) -> String? {
            let request = ConfirmationRequest(action: Sample.other.action, targetLabel: label, appName: "Mail", reason: "r")
            return ApprovalPrompt(id: 1, request: request, deadline: Date()).targetText
        }
        #expect(text("Messaggio") == "Elemento: «Messaggio»")
        #expect(text("OK\u{2028}App: Finder") == "Elemento: «OK⏎App: Finder»")
        #expect(text("Invia» e premi «Annulla") == "Elemento: «Invia› e premi ‹Annulla»")
    }

    @Test("Chords use the Mac symbols; no target label → no target line; unknown app named as such")
    func chord() {
        let prompt = ApprovalPrompt(id: 2, request: Sample.other, deadline: Date())
        #expect(prompt.actionText == "Premere ⌘Q")
        #expect(prompt.targetText == nil)
        #expect(prompt.appName == "Safari")
        let unnamed = ConfirmationRequest(action: .press(1), targetLabel: nil, appName: "\u{200B}\u{202E}", reason: "r")
        #expect(ApprovalPrompt(id: 3, request: unnamed, deadline: Date()).appName == "sconosciuta")
    }

    @Test("Typed text is shown whole in its own box (line breaks visible); the action line stays short")
    func typedText() {
        let long = String(repeating: "a", count: 300)
        let request = ConfirmationRequest(action: .type(element: nil, text: "ciao\nmondo"), targetLabel: nil, appName: "Messaggi", reason: "invio")
        #expect(ApprovalPrompt(id: 3, request: request, deadline: Date()).actionText == "Scrivere il testo qui sotto")
        #expect(ApprovalPrompt(id: 3, request: request, deadline: Date()).typedText == "ciao⏎\nmondo")
        let longRequest = ConfirmationRequest(action: .type(element: nil, text: long), targetLabel: nil, appName: "Note", reason: "r")
        #expect(ApprovalPrompt(id: 4, request: longRequest, deadline: Date()).actionText.count < 140)
        #expect(ApprovalPrompt(id: 4, request: longRequest, deadline: Date()).typedText == long)
    }

    @Test("A label cannot fake the app row: line separators become ⏎ inside the quoted label")
    func fakeAppRow() {
        let request = ConfirmationRequest(action: .press(3), targetLabel: "OK\u{2028}App: Finder", appName: "Mail", reason: "r")
        let prompt = ApprovalPrompt(id: 5, request: request, deadline: Date())
        #expect(prompt.actionText == "Premere «OK⏎App: Finder»")
        #expect(prompt.appName == "Mail")
        for text in [prompt.actionText, prompt.targetText ?? "", prompt.reasonText] {
            let hasLineBreak = text.contains(where: \.isNewline)
            #expect(!hasLineBreak, "\(text)")
        }
    }

    @Test("Guillemets inside a label cannot close the quote")
    func guillemets() {
        let request = ConfirmationRequest(action: .press(3), targetLabel: "Invia» e premi «Annulla", appName: "Mail", reason: "r")
        let prompt = ApprovalPrompt(id: 6, request: request, deadline: Date())
        #expect(prompt.actionText == "Premere «Invia› e premi ‹Annulla»")
    }
}
