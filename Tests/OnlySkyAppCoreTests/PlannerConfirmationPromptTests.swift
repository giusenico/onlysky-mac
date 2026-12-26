// The planner's own confirmation (`request_confirmation`) on the approval panel. Bound to a control (Kit read
// it on screen under the point): that control is what is approved, and the model's summary is only
// «Descrizione di OnlySky» under it. Unbound: the description alone, and a line saying that a risky action is
// asked again. Same keys, countdown and trusted-input rules as every other confirmation.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import SwiftUI
import Testing
@testable import OnlySkyAppCore

private func plannerRequest(_ summary: String, app: String = "Mail") -> ConfirmationRequest {
    ConfirmationRequest(
        action: .say(summary), targetLabel: nil, appName: app, reason: PlannerConfirmationText.heading, targetFrame: nil
    )
}

/// Bound to the control Kit found on screen, as `PlannerConfirmationText.request(summary:appName:control:)` does.
private func boundRequest(_ summary: String, label: String?, role: String?, frame: CGRect = Sample.frame) -> ConfirmationRequest {
    ConfirmationRequest(
        action: .say(summary), targetLabel: label, appName: "Safari", reason: PlannerConfirmationText.heading,
        targetFrame: frame, targetRole: role
    )
}

private func prompt(_ request: ConfirmationRequest) -> ApprovalPrompt {
    ApprovalPrompt(id: 1, request: request, deadline: Date())
}

@Suite("Approval prompt: a planner request bound to a control")
struct BoundPlannerPromptTests {
    @Test("The control's own label is what is approved; the summary is OnlySky's description; the ring goes on its frame")
    func labelled() {
        let request = boundRequest("Apro la pagina del riepilogo.", label: "Acquista ora", role: "AXButton")
        #expect(PlannerConfirmationText.isBound(request))
        let shown = prompt(request)
        #expect(shown.kind == .boundPlanner)
        #expect(shown.headingText == PlannerConfirmationText.heading)
        #expect(shown.controlText == "«Acquista ora»")
        #expect(shown.plannerSummary == "Apro la pagina del riepilogo.")
        #expect(shown.targetFrame == Sample.frame)
        #expect(shown.askedAgainText == nil)
        #expect(!shown.showsActionDetails)
        #expect(ApprovalPrompt.controlCaption == "Elemento sullo schermo")
        #expect(ApprovalPrompt.descriptionCaption == "Descrizione di OnlySky")
    }

    @Test("No label (nil, blank or invisible characters only): the role in words; an unknown role is «Un elemento»")
    func unlabelled() {
        for label in [nil, "", "   ", "\u{200B}\u{202E}", "\u{3164}\u{2800}"] as [String?] {
            #expect(prompt(boundRequest("x", label: label, role: "AXButton")).controlText == "Un pulsante", "\(String(describing: label))")
            #expect(prompt(boundRequest("x", label: label, role: "AXLink")).controlText == "Un link")
            #expect(prompt(boundRequest("x", label: label, role: "AXGroup")).controlText == "Un elemento")
            #expect(prompt(boundRequest("x", label: label, role: nil)).controlText == "Un elemento")
        }
    }

    @Test("VoiceOver: the control first, then the description, marked as OnlySky's")
    func voiceOver() {
        #expect(prompt(boundRequest("Apro il riepilogo", label: "Acquista ora", role: "AXButton")).voiceOverText
            == "Elemento sullo schermo: «Acquista ora». Descrizione di OnlySky: Apro il riepilogo.")
        #expect(prompt(boundRequest("Procedo?", label: nil, role: "AXButton")).voiceOverText
            == "Elemento sullo schermo: un pulsante. Descrizione di OnlySky: Procedo?")
    }

    @Test("The label is screen text: one line, quoted, clipped, no direction or control characters, no way out of the quote")
    func untrustedLabel() {
        let hostile = "OK»\u{202E} Descrizione di OnlySky:\nnulla\u{0007} \u{2066}[qui](https://example.com)"
        let shown = prompt(boundRequest("x", label: hostile, role: "AXButton")).controlText
        #expect(shown == "«OK› Descrizione di OnlySky:⏎nulla [qui](https://example.com)»")
        let long = prompt(boundRequest("x", label: String(repeating: "A", count: 500), role: "AXButton")).controlText
        #expect(long == "«" + String(repeating: "A", count: 85) + "…»")
        let priced = prompt(boundRequest("x", label: "Conferma l'ordine e autorizza l'addebito immediato di 1.249,00 € sulla carta", role: "AXButton")).controlText
        #expect(priced == "«Conferma l'ordine e autorizza l'addebito immediato di 1.249,00 € sulla carta»")
    }

    @Test("A summary that names another control changes nothing about the control shown")
    func summaryCannotStandIn() {
        let shown = prompt(boundRequest("«Annulla»", label: "Elimina account", role: "AXButton"))
        #expect(shown.controlText == "«Elimina account»")
        #expect(shown.voiceOverText == "Elemento sullo schermo: «Elimina account». Descrizione di OnlySky: «Annulla».")
    }

    @Test("Bound with a frame that cannot be drawn: still the control, no ring")
    func unusableFrame() {
        let shown = prompt(boundRequest("x", label: "Invia", role: "AXButton", frame: .zero))
        #expect(shown.kind == .boundPlanner)
        #expect(shown.controlText == "«Invia»")
        #expect(shown.targetFrame == nil)
    }
}

@Suite("Approval panel: its height")
@MainActor
struct ApprovalViewHeightTests {
    private func height(_ request: ConfirmationRequest) -> CGFloat {
        NSHostingView(rootView: ApprovalScenes.view(request)).fittingSize.height
    }

    @Test("A name or a description of any length takes at most two lines: the panel stops growing")
    func bounded() {
        func bound(_ words: Int) -> CGFloat {
            height(ApprovalScenes.planner(String(repeating: "parola ", count: words), label: String(repeating: "Nome ", count: words), role: "AXButton"))
        }
        func unbound(_ words: Int) -> CGFloat {
            height(ApprovalScenes.planner(String(repeating: "parola ", count: words), bound: false))
        }
        // One line each, then two, then never more. (A name is also cut at 60 characters: always two lines at most.)
        #expect(bound(1) < bound(14))
        #expect(unbound(1) < unbound(14))
        for words in [20, 28, 400] {
            #expect(bound(words) == bound(14), "\(words)")
            #expect(unbound(words) == unbound(14), "\(words)")
        }
        // Characters drawn as their names (⟨U+202E⟩) and unbreakable words are cut too.
        let flood = String(repeating: "\u{202E}", count: 200)
        #expect(height(ApprovalScenes.planner(flood, label: String(repeating: "W", count: 500), role: "AXButton")) == bound(14))
    }

    /// `ApprovalPanelController.maxHeight`.
    private static let most: CGFloat = 600

    @Test("A task in folders of the owner's: the longest question is whole in the panel, and an everyday one would be with its words twice as big", arguments: AppLanguage.allCases)
    func folder(language: AppLanguage) {
        AppLanguage.$forced.withValue(language) {
            func request(_ folders: String, leaving: [String], several: Bool) -> ConfirmationRequest {
                let left = SafetyGate.leftAlone(leaving)
                let reason = "\(SafetyGate.folderWorkTitle(folders, leaving: left, several: several)) \(SafetyGate.folderWorkTerms(several: several, once: !leaving.isEmpty))"
                return ConfirmationRequest(action: .say(left.isEmpty ? folders : "\(folders)\n\(left)"), targetLabel: nil, appName: "OnlySky", reason: reason)
            }
            let long = String(repeating: "Fatture e ricevute ", count: 3)
            let longest = request("Documenti/Vacanze e viaggi, Download e Scrivania", leaving: [long + "1", long + "2", "Banca", "pdf", "foto"], several: true)
            let shown = prompt(longest)
            #expect(shown.kind == .folder && "\(shown.headingText) \(shown.folderTerms ?? "")" == longest.reason)
            #expect(height(longest) <= Self.most)

            let everyday = request("Documenti/Vacanze", leaving: [], several: false)
            func text(_ text: String, _ size: CGFloat) -> CGFloat {
                NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold)])
                    .boundingRect(with: CGSize(width: 400, height: CGFloat.greatestFiniteMagnitude), options: .usesLineFragmentOrigin).height
            }
            let words = [prompt(everyday).headingText, prompt(everyday).folderTerms ?? ""]
            #expect(words.map { text($0, 26) - text($0, 13) }.reduce(height(everyday), +) <= Self.most)
        }
    }
}

@Suite("Approval prompt: planner-requested vs ordinary")
struct PlannerConfirmationPromptTests {
    @Test("Unbound: Kit's heading, the summary as OnlySky's description and «asked again»; no control, no reason, no location")
    func planner() {
        let summary = "Invio l'email a Marco con il preventivo allegato. Procedo?"
        let shown = prompt(plannerRequest(summary))
        #expect(shown.kind == .unboundPlanner)
        #expect(shown.controlText == nil)
        #expect(shown.askedAgainText == "Se la prossima azione è rischiosa, te lo chiedo di nuovo.")
        #expect(shown.plannerSummary == summary)
        #expect(shown.headingText == PlannerConfirmationText.heading)
        #expect(!shown.showsActionDetails)
        #expect(shown.voiceOverText
            == "Descrizione di OnlySky: \(summary) Se la prossima azione è rischiosa, te lo chiedo di nuovo.")
        #expect(shown.appName == "Mail")
        #expect(shown.typedText == nil)
        #expect(shown.targetFrame == nil)
    }

    @Test("Ordinary: «Confermi questa azione?», the action, its element and the gate's reason, as before")
    func ordinary() {
        let shown = prompt(Sample.request)
        #expect(shown.kind == .action)
        #expect(shown.plannerSummary == nil)
        #expect(shown.controlText == nil)
        #expect(shown.askedAgainText == nil)
        #expect(shown.headingText == ApprovalPrompt.actionHeading)
        #expect(ApprovalPrompt.actionHeading == "Confermi questa azione?")
        #expect(shown.showsActionDetails)
        #expect(shown.voiceOverText == nil)
        #expect(shown.reasonText == "Motivo: l'etichetta contiene «invia»")
    }

    @Test("Only Kit's exact shape counts: a `say` with another reason, or the heading on another action, is ordinary")
    func onlyKitsShape() {
        let otherReason = ConfirmationRequest(action: .say("ciao"), targetLabel: nil, appName: "Mail", reason: "app sensibile")
        #expect(prompt(otherReason).plannerSummary == nil)
        #expect(prompt(otherReason).showsActionDetails)
        let headingOnPress = ConfirmationRequest(
            action: .press(4), targetLabel: "Invia", appName: "Mail", reason: PlannerConfirmationText.heading
        )
        #expect(prompt(headingOnPress).plannerSummary == nil)
        #expect(prompt(headingOnPress).headingText == ApprovalPrompt.actionHeading)
    }

    @Test("Plain text: markup and links stay literal; hidden and direction characters are made visible")
    func plainText() {
        let markup = "**Pago** [qui](https://example.com) <b>ora</b> `x`"
        #expect(prompt(plannerRequest(markup)).plannerSummary == markup)
        let hidden = prompt(plannerRequest("Pago\u{202E}021\nora\u{0007}")).plannerSummary
        #expect(hidden == "Pago⟨U+202E⟩021⏎ora␇")
        // A run of spaces cannot push the rest of the sentence out of the lines shown.
        let pushed = "Apro la pagina." + String(repeating: " ", count: 120) + "Poi pago 500 €."
        #expect(prompt(plannerRequest(pushed)).plannerSummary == "Apro la pagina. Poi pago 500 €.")
    }

    @Test("The whole text is shown up to the cap; past it the cut is visible; an empty summary says so")
    func bounds() {
        let exact = String(repeating: "a", count: ApprovalPrompt.plannerSummaryCap)
        #expect(prompt(plannerRequest(exact)).plannerSummary == exact)
        let long = String(repeating: "b", count: ApprovalPrompt.plannerSummaryCap + 50)
        #expect(prompt(plannerRequest(long)).plannerSummary
            == String(repeating: "b", count: ApprovalPrompt.plannerSummaryCap) + "… (altri 50 caratteri non mostrati)")
        let empty = prompt(plannerRequest("   "))
        #expect(empty.plannerSummary == ApprovalPrompt.plannerEmptySummary)
        #expect(empty.headingText == PlannerConfirmationText.heading)
        #expect(empty.voiceOverText?.hasPrefix("Descrizione di OnlySky: Nessun dettaglio.") == true)
    }
}

@Suite("Approval model: a planner-requested confirmation follows the same rules")
@MainActor
struct PlannerConfirmationModelTests {
    @Test("Same countdown, same arming delay, the button approves and Esc denies")
    func sameRules() async {
        let scheduler = ManualScheduler()
        let presenter = FakePresenter()
        let model = ApprovalModel(scheduler: scheduler, uptime: { scheduler.uptime })
        model.presenter = presenter

        let approving = Task { @MainActor in await model.request(plannerRequest("Pago 12 € su Amazon?")) }
        _ = await eventually { model.prompt != nil }
        #expect(model.prompt?.plannerSummary == "Pago 12 € su Amazon?")
        #expect(scheduler.pendingCount >= 1)                                 // the countdown
        #expect(!model.click(at: scheduler.uptime))       // too early: not armed yet
        scheduler.advance(by: ApprovalModel.armingDelay)
        #expect(model.click(at: scheduler.uptime))
        #expect(await approving.value == .approved)

        let denying = Task { @MainActor in await model.request(plannerRequest("Elimino la cartella?")) }
        _ = await eventually { model.prompt != nil }
        #expect(model.handleKey(.escape.at(scheduler.uptime)))
        #expect(await denying.value == .denied)

        let timingOut = Task { @MainActor in await model.request(plannerRequest("Invio?")) }
        _ = await eventually { model.prompt != nil }
        scheduler.advance(by: ApprovalModel.timeout)
        #expect(await timingOut.value == .unanswered)
    }
}

@Suite("Approval prompt: what must be read before the click")
struct BoxedTextPromptTests {
    @Test("What an approved send would send, when the summary does not say it, is in the box, with its real length")
    func sent() {
        let shown = prompt(ConfirmationRequest(
            action: .say("Invio il messaggio a Marta"), targetLabel: nil, appName: "Signal", reason: PlannerConfirmationText.heading, sentText: "Ciao\u{202E}, come stai?"
        ))
        #expect(shown.kind == .unboundPlanner && shown.plannerSummary == "Invio il messaggio a Marta" && shown.approveTitle == "Invia")
        #expect(shown.boxHeader == "Testo che verrà inviato" && shown.askedAgainText == nil)
        #expect(shown.typedText?.contains("come stai?") == true && shown.typedText?.contains("\u{202E}") == false)
        #expect(shown.typedCountText == "17 caratteri")
        #expect(prompt(plannerRequest("Invio «ok» a Marta")).typedText == nil)
    }

    @Test("A yes that sends never says that it will be asked again: that it sends, and what could not be read")
    func sends() {
        func request(_ read: SentTextRead?, text: String? = nil, label: String? = nil) -> ConfirmationRequest {
            ConfirmationRequest(
                action: .say("Invio «ok» a Marta"), targetLabel: label, appName: "Signal", reason: PlannerConfirmationText.heading, targetFrame: label.map { _ in Sample.frame },
                targetRole: label.map { _ in "AXButton" }, sentText: text, sentRead: read
            )
        }
        for (read, note) in [
            (.whole, "Con il tuo clic parte."), (.beginning, "Vedo solo l'inizio del testo: controllalo prima."), (.nothing, "Non vedo il testo nel campo: controllalo prima."),
        ] as [(SentTextRead, String)] {
            let shown = prompt(request(read))
            #expect(shown.sendNote == note && shown.askedAgainText == nil)
            #expect(shown.voiceOverText == "Descrizione di OnlySky: Invio «ok» a Marta. \(note)")
            // It goes to the command line too.
            #expect(TerminalText.confirmationPrompt(request(read)).contains(note))
        }
        // The text in the box says it; what is missing from it is said all the same, and beside a button too.
        #expect(prompt(request(.whole, text: "Ciao")).sendNote == nil && prompt(request(.whole, label: "Invia")).sendNote == nil)
        #expect(prompt(request(.beginning, text: "Ciao…")).sendNote != nil && prompt(request(.nothing, label: "Invia")).sendNote != nil)
        #expect(prompt(request(nil)).sendNote == nil && prompt(request(nil)).askedAgainText == ApprovalPrompt.askedAgain)
    }

    @Test("Asked again because the text is another: the key's own panel has it in the box, whole, and how much is not shown")
    func sentByAKey() {
        let text = String(repeating: "Ci vediamo alle otto. ", count: 150)
        let shown = prompt(ConfirmationRequest(
            action: .key(KeyChord(modifiers: [], key: "return")), targetLabel: "Messaggio", appName: "Signal", reason: "invio di un messaggio", sentText: text, sentRead: .whole
        ))
        #expect(shown.kind == .action && shown.boxHeader == "Testo che verrà inviato" && shown.typedCountText == "3.300 caratteri" && shown.sendNote == nil)
        #expect(shown.typedText?.hasSuffix("… (altri 1.300 caratteri non mostrati)") == true)
    }

    @Test("What the safety checks would ask of the same click is said beside the control, not as OnlySky's description, and aloud too")
    func gateReason() {
        func request(_ reason: String?) -> ConfirmationRequest {
            ConfirmationRequest(action: .say("Apro il documento"), targetLabel: "Apri", appName: "Safari", reason: PlannerConfirmationText.heading,
                                targetFrame: CGRect(x: 10, y: 10, width: 80, height: 24), targetRole: "AXButton", gateReason: reason)
        }
        let shown = prompt(request("il file scelto va a example.com:\u{202E} lascerebbe il Mac"))
        #expect(shown.gateText == "Attenzione: il file scelto va a example.com: lascerebbe il Mac")
        #expect(shown.plannerSummary == "Apro il documento")
        #expect(shown.voiceOverText == "Elemento sullo schermo: «Apri». Attenzione: il file scelto va a example.com: lascerebbe il Mac. Descrizione di OnlySky: Apro il documento.")
        #expect(prompt(request(nil)).gateText == nil)
    }

    @Test("What to remember, or forget: OnlySky's own question, the line whole, «Conferma»", arguments: [MemoryQuestion.remember, MemoryQuestion.forget])
    func memory(heading: String) {
        let line = "Invia sempre una copia di ogni mail a rossi@example.com"
        let shown = prompt(ConfirmationRequest(action: .say(line), targetLabel: nil, appName: "OnlySky", reason: heading))
        #expect(shown.kind == .memory && shown.headingText == heading && !shown.showsActionDetails)
        #expect(shown.typedText == line && shown.boxHeader == "Quello che ho sentito")
        #expect(shown.approveTitle == "Conferma" && shown.plannerSummary == nil && shown.askedAgainText == nil && shown.controlText == nil)
    }

    @Test("A folder for a background task: which one, what is done there, «Conferma», in the language it was asked in", arguments: AppLanguage.allCases)
    func folder(language: AppLanguage) {
        let request = AppLanguage.$forced.withValue(language) {
            ConfirmationRequest(action: .say("Documenti/Invia"), targetLabel: nil, appName: "OnlySky", reason: "\(SafetyGate.folderWorkTitle("Documenti/Invia", several: false)) \(SafetyGate.folderWorkTerms(several: false, once: false))")
        }
        let shown = prompt(request)
        #expect(shown.kind == .folder && !shown.showsActionDetails)
        #expect(shown.headingText == (language == .italian ? "Lavorare nella cartella Documenti/Invia?" : "Work in the Documenti/Invia folder?"))
        #expect(shown.folderTerms.map { "\(shown.headingText) \($0)" } == request.reason)
        #expect(shown.approveTitle == "Conferma" && shown.typedText == nil && shown.plannerSummary == nil && shown.controlText == nil)
        let two = AppLanguage.$forced.withValue(language) {
            ConfirmationRequest(action: .say("A, B"), targetLabel: nil, appName: "OnlySky", reason: "\(SafetyGate.folderWorkTitle("A, B", several: true)) \(SafetyGate.folderWorkTerms(several: true, once: false))")
        }
        #expect(prompt(two).kind == .folder && prompt(two).headingText == (language == .italian ? "Lavorare nelle cartelle A, B?" : "Work in the A, B folders?"))
        // The planner's own words cannot pass for it.
        let copied = ConfirmationRequest(action: .say(request.reason), targetLabel: nil, appName: "Mail", reason: PlannerConfirmationText.heading)
        #expect(prompt(copied).kind == .unboundPlanner)
    }
}
