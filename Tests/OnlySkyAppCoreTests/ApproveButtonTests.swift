// The approval panel's buttons themselves, drawn offscreen: their views take the click, a real one answers, anything else does not. Events are
// built here and handed to the view, never posted.
import AppKit
import OnlySkyContract
import OnlySkyPlatform
import SwiftUI
import Testing
@testable import OnlySkyAppCore

@Suite("The approval panel's buttons")
@MainActor
struct ApproveButtonTests {
    private func title(_ action: Action, label: String? = nil, reason: String) -> String {
        ApprovalPrompt(id: 1, request: ConfirmationRequest(action: action, targetLabel: label, appName: "Chat", reason: reason), deadline: Date()).approveTitle
    }

    @Test("«Invia» for what sends something, «Conferma» for the rest")
    func titles() {
        let send = KeyChord(modifiers: [], key: "return")
        #expect(title(.key(send), reason: "invio di un messaggio in Chat") == "Invia")
        #expect(title(.key(send), reason: "invio di una mail in Chat") == "Invia")
        #expect(title(.press(3), label: "Invia", reason: "parola sensibile: «invia»") == "Invia")
        #expect(title(.press(3), label: "Send now", reason: "il controllo del rischio dà 0.80") == "Invia")
        #expect(title(.press(3), label: "Elimina", reason: "parola sensibile: «elimina»") == "Conferma")
        #expect(title(.press(3), label: "Messaggio inviato", reason: "parola sensibile: «elimina»") == "Conferma")
        #expect(title(.key(KeyChord(modifiers: [.cmd], key: "q")), reason: "scorciatoia: cmd+q") == "Conferma")
        #expect(title(.press(3), reason: "") == "Conferma")
    }

    private func find(_ button: ApprovalButton, in view: NSView) -> ApprovalClickView? {
        if let found = view as? ApprovalClickView, found.button == button { return found }
        return view.subviews.lazy.compactMap { self.find(button, in: $0) }.first
    }

    private struct Panel {
        let model: ApprovalModel, presenter: FakePresenter, window: NSWindow, host: NSView, answer: Task<ConfirmationReply, Never>
    }

    /// The events' own clock, whatever they carry: `uptime` before them, the panel is far past the arming delay.
    private func panel(uptime: TimeInterval = -1_000) async throws -> Panel {
        let presenter = FakePresenter()
        let model = ApprovalModel(scheduler: ManualScheduler(), uptime: { uptime })
        model.presenter = presenter
        let answer = Task { await model.request(Sample.request) }
        #expect(await eventually { model.prompt != nil })
        let host = NSHostingView(rootView: ApprovalView(prompt: model.prompt, identity: ApprovalAppIdentity(), isLocated: false, textBoxHeight: 0, model: model))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return Panel(model: model, presenter: presenter, window: window, host: host, answer: answer)
    }

    private func event(_ type: CGEventType, at time: TimeInterval, in view: NSView, pid: Int64 = 0, marker: Int64 = 0) throws -> NSEvent {
        let point = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        let screen = try #require(view.window).convertPoint(toScreen: point)
        let main = NSScreen.screens.first?.frame.height ?? 0
        let source = CGEventSource(stateID: .hidSystemState)
        let click = try #require(CGEvent(
            mouseEventSource: source, mouseType: type, mouseCursorPosition: CGPoint(x: screen.x, y: main - screen.y), mouseButton: .left
        ))
        click.setIntegerValueField(.eventSourceUnixProcessID, value: pid)
        click.setIntegerValueField(.eventSourceUserData, value: marker)
        click.timestamp = CGEventTimestamp(time * 1_000_000_000)
        return try #require(NSEvent(cgEvent: click))
    }

    @Test("In the panel the button's view is what a click hits, first click included; a real click approves, OnlySky's own never")
    func click() async throws {
        let panel = try await panel()
        let (model, host) = (panel.model, panel.host)
        let button = try #require(find(.approve, in: host))
        let center = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: host.superview)
        #expect(host.hitTest(center) === button)
        #expect(button.acceptsFirstMouse(for: nil) && !button.mouseDownCanMoveWindow && !button.accessibilityPerformPress())

        for (pid, marker) in [(Int64(4242), Int64(0)), (0, SyntheticEventMarker.userData)] {
            button.mouseDown(with: try event(.leftMouseDown, at: 10, in: button, pid: pid, marker: marker))
            button.mouseUp(with: try event(.leftMouseUp, at: 10, in: button, pid: pid, marker: marker))
            #expect(model.prompt != nil && model.untrustedNotice == ApprovalModel.untrustedClickText)
        }
        button.mouseDown(with: try event(.leftMouseDown, at: 11, in: button))
        button.mouseUp(with: try event(.leftMouseUp, at: 11, in: button))
        #expect(model.prompt == nil && panel.presenter.log == ["present", "dismiss"])
        #expect(await panel.answer.value == .approved)
    }

    @Test("Both are easy to hit, and far enough apart that one is never the other; approve is the first, on the left")
    func sizes() async throws {
        let panel = try await panel()
        func frame(_ button: ApprovalButton) throws -> CGRect {
            let view = try #require(find(button, in: panel.host))
            return view.convert(view.bounds, to: panel.host)
        }
        let (approve, cancel) = (try frame(.approve), try frame(.cancel))
        #expect(approve.width >= 110 && approve.height >= 44 && cancel.width >= 44 && cancel.height >= 44)
        #expect(cancel.minX - approve.maxX >= 24)
        #expect(approve.minX == ApprovalView.horizontalPadding)
        panel.model.denyPending()
    }

    @Test("The buttons and the whole countdown fit on one line, whatever the button says, in both languages", arguments: [AppLanguage.italian, .english])
    func oneLine(language: AppLanguage) {
        AppLanguage.$forced.withValue(language) {
            for reason in ["parola sensibile: «elimina»", "invio di un messaggio in Chat"] {
                let request = ConfirmationRequest(action: .key(KeyChord(modifiers: [], key: "return")), targetLabel: nil, appName: "Chat", reason: reason)
                let prompt = ApprovalPrompt(id: 1, request: request, deadline: Date() + ApprovalModel.timeout)
                let view = ApprovalView(
                    prompt: prompt, identity: ApprovalAppIdentity(), isLocated: false, textBoxHeight: 0, model: ApprovalModel(scheduler: ManualScheduler())
                )
                let needed = NSHostingView(rootView: view.buttonsRow(prompt).fixedSize()).fittingSize.width
                #expect(needed <= ApprovalView.width - 2 * ApprovalView.horizontalPadding, "\(prompt.approveTitle)")
            }
        }
    }

    @Test("«Annulla» is only ever a no: a real click denies, also before the other button counts; OnlySky's own does nothing")
    func cancel() async throws {
        // The panel has just appeared for these clicks: too early to approve.
        let panel = try await panel(uptime: 10.9)
        let model = panel.model
        let (approve, cancel) = (try #require(find(.approve, in: panel.host)), try #require(find(.cancel, in: panel.host)))
        #expect(!cancel.accessibilityPerformPress() && cancel.acceptsFirstMouse(for: nil))
        cancel.mouseDown(with: try event(.leftMouseDown, at: 11, in: cancel, marker: SyntheticEventMarker.userData))
        cancel.mouseUp(with: try event(.leftMouseUp, at: 11, in: cancel, marker: SyntheticEventMarker.userData))
        #expect(model.prompt != nil && model.untrustedNotice == ApprovalModel.untrustedClickText)
        // Pressed on one and let go on the other: nothing.
        cancel.mouseDown(with: try event(.leftMouseDown, at: 11, in: cancel))
        cancel.mouseUp(with: try event(.leftMouseUp, at: 11, in: approve))
        #expect(model.prompt != nil)
        cancel.mouseDown(with: try event(.leftMouseDown, at: 11, in: cancel))
        #expect(!model.buttonReleased(.click().at(11), on: .approve, inside: true) && model.prompt != nil)
        cancel.mouseDown(with: try event(.leftMouseDown, at: 11, in: cancel))
        cancel.mouseUp(with: try event(.leftMouseUp, at: 11, in: cancel))
        #expect(model.prompt == nil && panel.presenter.log == ["present", "dismiss"])
        #expect(await panel.answer.value == .denied)
    }
}
