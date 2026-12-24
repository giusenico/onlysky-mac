// The approval panel's button itself, drawn offscreen: its view takes the click, a real one approves, anything else does not. Events are
// built here and handed to the view, never posted.
import AppKit
import OnlySkyContract
import OnlySkyPlatform
import SwiftUI
import Testing
@testable import OnlySkyAppCore

@Suite("The approval panel's button")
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
        #expect(title(.press(3), label: "Send now", reason: "rischio 0.80 secondo il decider") == "Invia")
        #expect(title(.press(3), label: "Elimina", reason: "parola sensibile: «elimina»") == "Conferma")
        #expect(title(.press(3), label: "Messaggio inviato", reason: "parola sensibile: «elimina»") == "Conferma")
        #expect(title(.key(KeyChord(modifiers: [.cmd], key: "q")), reason: "scorciatoia: cmd+q") == "Conferma")
        #expect(title(.press(3), reason: "") == "Conferma")
    }

    private func find(_ view: NSView) -> ApproveClickView? {
        view as? ApproveClickView ?? view.subviews.lazy.compactMap { self.find($0) }.first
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
        let scheduler = ManualScheduler()
        let presenter = FakePresenter()
        // The events' own clock, whatever they carry: far past the arming delay.
        let model = ApprovalModel(scheduler: scheduler, uptime: { -1_000 })
        model.presenter = presenter
        let asking = Task { await model.request(Sample.request) }
        #expect(await eventually { model.prompt != nil })
        let prompt = try #require(model.prompt)
        let host = NSHostingView(rootView: ApprovalView(prompt: prompt, identity: ApprovalAppIdentity(), isLocated: false, textBoxHeight: 0, model: model))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()

        let button = try #require(find(host))
        #expect(button.bounds.width >= 90 && button.bounds.height >= 30)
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
        #expect(model.prompt == nil && presenter.log == ["present", "dismiss"])
        #expect(await asking.value == true)
    }
}
