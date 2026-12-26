// The approval panel never shows «l'elemento #N» or coordinates: the request's target label, else the
// request's own `targetRole` in words (Kit fills both from the same control), else a neutral «questo
// elemento» / «questo punto».
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@Suite("Approval panel: names, never ids")
@MainActor
struct ApprovalTargetNameTests {
    private func shown(_ model: ApprovalModel, _ request: ConfirmationRequest) async -> ApprovalPrompt? {
        let task = Task { @MainActor in await model.request(request) }
        _ = await eventually { model.prompt != nil }
        let prompt = model.prompt
        model.denyPending()
        _ = await task.value
        return prompt
    }

    private func request(_ action: Action, label: String?, role: String? = nil) -> ConfirmationRequest {
        ConfirmationRequest(action: action, targetLabel: label, appName: "Mail", reason: "r", targetRole: role)
    }

    @Test("No label: the request's own role in words; a label wins; an unknown role says «questo elemento»")
    func role() async {
        let model = ApprovalModel(scheduler: ManualScheduler())
        for label in [nil, "", " ", "\u{200B}"] as [String?] {
            #expect(await shown(model, request(.press(4), label: label, role: "AXButton"))?.actionText == "Premere un pulsante")
        }
        #expect(await shown(model, request(.pointerClick(x: 1234, y: 987, button: .right, count: 1, modifiers: []), label: nil, role: "AXButton"))?.actionText
            == "Fare clic destro su un pulsante")
        #expect(await shown(model, request(.press(4), label: "Invia", role: "AXButton"))?.actionText == "Premere «Invia»")
        #expect(await shown(model, request(.press(4), label: nil, role: "AXGroup"))?.actionText == "Premere questo elemento")
        #expect(await shown(model, request(.press(4), label: nil))?.actionText == "Premere questo elemento")
    }

    @Test("Typing into an unnamed element: «in questo elemento», or the role")
    func typing() async {
        let model = ApprovalModel(scheduler: ManualScheduler())
        #expect(await shown(model, request(.type(element: 7, text: "ciao"), label: nil))?.actionText == "Scrivere il testo qui sotto in questo elemento")
        #expect(await shown(model, request(.type(element: 7, text: "ciao"), label: nil, role: "AXSecureTextField"))?.actionText
            == "Scrivere il testo qui sotto in un campo password")
    }

    @Test("No prompt text shows an id or coordinates, for any action without a label")
    func neverIDs() {
        let actions: [Action] = [
            .press(41), .clickElement(42), .clickPoint(x: 1234, y: 987), .type(element: 43, text: "a"),
            .pointerClick(x: 1234, y: 987, button: .left, count: 2, modifiers: [.shift]), .drag(fromX: 1234, fromY: 987, toX: 1111, toY: 999, modifiers: []),
            .movePointer(x: 1234, y: 987), .stroke(points: [StrokePoint(x: 1234, y: 987)], holdMs: 500, smooth: false, modifiers: []),
            .stroke(points: [StrokePoint(x: 1234, y: 987), StrokePoint(x: 1111, y: 999)], holdMs: 0, smooth: false, modifiers: []),
        ]
        for action in actions {
            for role in [nil, "AXButton"] as [String?] {
                let prompt = ApprovalPrompt(id: 1, request: request(action, label: nil, role: role), deadline: Date())
                let texts = [prompt.actionText, prompt.targetText ?? "", prompt.headingText]
                for text in texts {
                    for forbidden in ["#", "41", "42", "43", "1234", "987", "1111", "999"] {
                        #expect(!text.contains(forbidden), "\(text)")
                    }
                }
            }
        }
    }
}
