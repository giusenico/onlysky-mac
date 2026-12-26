// SessionEvent → the bar's state and what it draws, one test per event case (the old HUD's and caption's
// rules, now in one place).
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

func reduceBar(_ events: [SessionEvent], mode: ExecutionMode = .dryRun, from start: BarState = BarState(),
               phase: VoicePreparationModel.Phase? = nil, lookup: ((Int) -> String?)? = nil) -> BarState {
    events.reduce(start) { BarReducer.reduce($0, $1, mode: mode, elementLabel: lookup, voicePhase: phase) }
}

func barContent(_ events: [SessionEvent], mode: ExecutionMode = .dryRun) -> BarContent? {
    BarContent(state: reduceBar(events, mode: mode))
}

@Suite("Bar: what each moment shows")
struct BarMomentTests {
    private static let invia = UIElement(id: 4, role: "AXButton", label: "Invia", value: nil, frame: Sample.frame, enabled: true, focused: false, secure: false)

    @Test("Resting: nothing (the «In ascolto» pill is the model's, with continuous listening on)")
    func resting() {
        #expect(BarContent(state: BarState()) == nil)
        #expect(BarContent.resting.text == "In ascolto")
        #expect(BarContent.resting.mark == .resting)
        #expect(BarContent.resting.isResting)
    }

    @Test("Hearing: «Ti ascolto…», then the live transcript; the previous turn is gone")
    func hearing() {
        var previous = reduceBar([.heard("apri Safari"), .spoke("Fatto.")])
        previous.targetFrame = Sample.frame
        let listening = reduceBar([.state(.listening)], from: previous)
        #expect(listening.message == nil)
        #expect(listening.utterance == nil)
        #expect(listening.targetFrame == nil)
        #expect(BarContent(state: listening) == BarContent(mark: .listening, text: "Ti ascolto…", emphasis: .quiet))
        let live = reduceBar([.partial("scorri"), .partial("scorri giù")], from: listening)
        #expect(BarContent(state: live) == BarContent(mark: .listening, text: "scorri giù", emphasis: .primary))
    }

    @Test("Thinking: the owner's sentence and «Ci penso…», with the route's note")
    func thinking() {
        let content = barContent([.heard("scorri giù"), .state(.thinking), .routed(.executor)])
        #expect(content == BarContent(mark: .thinking, utterance: "«scorri giù»", text: "Ci penso…", emphasis: .quiet, detail: "Chiedo al modello…"))
    }

    @Test("What it thinks with is said while it thinks, not under everything that follows")
    func routeNoteOnlyThinking() {
        let thinking: [SessionEvent] = [.heard("prenota il volo"), .state(.thinking), .routed(.planner)]
        #expect(barContent(thinking)?.detail == "Guardo lo schermo")
        #expect(barContent(thinking + [.state(.acting), .willPerform(.open(app: "Safari"), frame: nil)], mode: .act)?.detail == nil)
        #expect(barContent(thinking + [.state(.awaitingConfirmation)])?.detail == nil)
    }

    @Test("Acting in agisci: the sentence and the action line, replacing itself; ✓ when it went through")
    func actingAct() {
        let events: [SessionEvent] = [.heard("apri Firefox"), .state(.acting), .willPerform(.open(app: "Firefox"), frame: nil)]
        #expect(barContent(events, mode: .act) == BarContent(mark: .acting, utterance: "«apri Firefox»", actionLine: "Apro Firefox"))
        let done = reduceBar(events + [.performed(.open(app: "Firefox"), .ok)], mode: .act)
        #expect(done.actionLine == "Apro Firefox")
        #expect(done.actionDone)
        let next = reduceBar([.willPerform(.scroll(.down, amount: 3), frame: nil)], mode: .act, from: done)
        #expect(next.actionLine == "Scorro giù")
        #expect(!next.actionDone)
        // Say, ask, escalate and done leave the line as it was.
        #expect(reduceBar([.willPerform(.say("ciao"), frame: nil)], mode: .act, from: next).actionLine == "Scorro giù")
    }

    @Test("Acting in dry-run: «Farei: …» with the dry-run note")
    func actingDryRun() {
        let content = barContent([.heard("premi invia"), .state(.acting), .willPerform(.press(4), frame: Sample.frame)])
        #expect(content?.actionLine == "Farei: clic")
        #expect(content?.detail == "Guida: non tocco nulla")
        #expect(content?.mark == .acting)
    }

    @Test("Reply: the sentence and the reply as the main text; the action line makes way")
    func reply() {
        let state = reduceBar([.heard("che ore sono"), .state(.thinking), .willPerform(.scroll(.down, amount: 1), frame: nil),
                               .spoke("Sono le dieci."), .state(.idle)], mode: .act)
        #expect(BarContent(state: state) == BarContent(mark: .reply, utterance: "«che ore sono»", text: "Sono le dieci."))
    }

    @Test("Narration during a run is the live line under the action line; a question gets its own mark")
    func narrationAndQuestion() {
        let running = barContent([.heard("cerca"), .state(.thinking), .willPerform(.open(app: "Safari"), frame: nil),
                                  .replyPartial("Apro Safari e cerco")], mode: .act)
        #expect(running == BarContent(mark: .thinking, utterance: "«cerca»", actionLine: "Apro Safari",
                                      text: "Apro Safari e cerco", emphasis: .writing))
        let question = barContent([.heard("apri il file"), .spoke("Quale file?"), .state(.idle)])
        #expect(question?.mark == .question)
        #expect(question?.isQuestion == true)
    }

    @Test("Awaiting a confirmation and a background task have their own line")
    func awaitingAndBackground() {
        #expect(barContent([.state(.awaitingConfirmation)]) == BarContent(mark: .awaiting, text: "In attesa del tuo clic. Esc annulla", emphasis: .warning))
        #expect(barContent([.routed(.background("riordina")), .state(.background)])
            == BarContent(mark: .background, text: "In background", emphasis: .quiet))
    }

    @Test("Targets: label, else role, from the route or the host's table; a new turn forgets them; never an id")
    func labels() {
        let routed: [SessionEvent] = [.heard("premi invia"), .routed(.element(ElementMatch(element: Self.invia, score: 1, action: .press(4))))]
        #expect(reduceBar(routed + [.willPerform(.press(4), frame: nil)], mode: .act).actionLine == "Clic su «Invia»")
        #expect(reduceBar(routed + [.willPerform(.press(4), frame: nil)]).actionLine == "Farei: clic su «Invia»")
        #expect(reduceBar(routed + [.willPerform(.press(9), frame: nil)], mode: .act).actionLine == "Clic")
        #expect(reduceBar(routed + [.heard("altro"), .willPerform(.press(4), frame: nil)], mode: .act).actionLine == "Clic")
        #expect(reduceBar(routed + [.state(.listening), .willPerform(.press(4), frame: nil)], mode: .act).actionLine == "Clic")
        let unnamed = UIElement(id: 5, role: "AXCheckBox", label: "", value: nil, frame: Sample.frame, enabled: true, focused: false, secure: false)
        let roleOnly: [SessionEvent] = [.heard("spunta"), .routed(.element(ElementMatch(element: unnamed, score: 1, action: .press(5))))]
        #expect(reduceBar(roleOnly + [.willPerform(.press(5), frame: nil)], mode: .act).actionLine == "Clic su una casella")
        let lookup: (Int) -> String? = { $0 == 7 ? "Cerca" : nil }
        #expect(reduceBar([.willPerform(.clickElement(7), frame: nil)], mode: .act, lookup: lookup).actionLine == "Clic su «Cerca»")
        #expect(reduceBar([.willPerform(.clickElement(7), frame: nil)], lookup: lookup).actionLine == "Farei: clic su «Cerca»")
    }

    @Test("The target frame: from willPerform (when usable) until the outcome")
    func targetFrame() {
        let start = reduceBar([.willPerform(.press(4), frame: Sample.frame)], mode: .act)
        #expect(start.targetFrame == Sample.frame)
        for outcome in [SessionEvent.performed(.press(4), .ok), .skipped("x"), .denied(.press(4), "no"), .failed("x"), .finished(Sample.record)] {
            #expect(reduceBar([outcome], mode: .act, from: start).targetFrame == nil, "\(outcome)")
        }
        #expect(reduceBar([.willPerform(.press(4), frame: CGRect(x: 0, y: 0, width: 0, height: 0))], mode: .act).targetFrame == nil)
    }
}

@Suite("Bar: warnings and errors")
struct BarMessageTests {
    @Test("Outcomes: stale → warning, failed → error with the reason; denied names the action, never typed text")
    func outcomes() {
        let start = reduceBar([.willPerform(.press(4), frame: Sample.frame)], mode: .act)
        let stale = reduceBar([.performed(.press(4), .staleTarget)], mode: .act, from: start)
        #expect(stale.message == BarMessage(kind: .warning, text: "Non eseguito: l'elemento è cambiato", detail: "clic"))
        #expect(stale.actionLine == nil)
        #expect(BarContent(state: stale)?.mark == .warning)
        let failed = reduceBar([.performed(.press(4), .failed("AXPress rifiutato"))], mode: .act, from: start)
        #expect(failed.message == BarMessage(kind: .error, text: "Non riuscito: clic", detail: "AXPress rifiutato"))
        #expect(BarContent(state: failed)?.mark == .error)
        let denied = reduceBar([.denied(.type(element: 2, text: "segreto123"), "campo password")], mode: .act)
        #expect(denied.message == BarMessage(kind: .warning, text: "Negato: scrivere un testo", detail: "campo password"))
        let shown = [BarContent(state: denied)?.text, BarContent(state: denied)?.detail].compactMap { $0 }.joined(separator: " ")
        #expect(shown.range(of: "segreto123") == nil)
    }

    @Test("skipped and failed: the reason as a warning, the error whole up to 400 characters")
    func skippedAndFailed() throws {
        #expect(reduceBar([.skipped("dry-run: richiederebbe conferma — invia")]).message?.kind == .warning)
        let failed = reduceBar([.failed("Manca la chiave API")])
        #expect(BarContent(state: failed) == BarContent(mark: .error, text: "Manca la chiave API", emphasis: .error))
        let flood = String(repeating: "a", count: 2000)
        let clipped = try #require(reduceBar([.failed(flood)]).message?.text)
        #expect(clipped.count <= BarReducer.maxMessage + 1)
        #expect(BarReducer.maxMessage >= 300)
    }

    @Test("The voice: not downloaded vs being prepared vs unavailable; ready shows nothing")
    func voice() {
        for phase in [VoicePreparationModel.Phase.notPrepared, .failed("rete assente")] {
            let state = reduceBar([.voice(.preparing)], phase: phase)
            #expect(state.message == BarMessage(kind: .warning, text: "Voce non scaricata",
                                                detail: "Scaricala da «⋯ › Permessi e voce…»; intanto scrivi i comandi dal menu."))
            #expect(state.voice == .preparing)
        }
        for phase in [VoicePreparationModel.Phase.preparing, .ready, nil] {
            #expect(reduceBar([.voice(.preparing)], phase: phase).message
                == BarMessage(kind: .warning, text: "Voce in preparazione", detail: "Intanto puoi scrivere i comandi dal menu di OnlySky."))
        }
        let ready = reduceBar([.voice(.ready)])
        #expect(ready.voice == .ready)
        #expect(BarContent(state: ready) == nil)
        #expect(reduceBar([.voice(.unavailable("rete assente"))]).message == BarMessage(kind: .error, text: "Voce non disponibile", detail: "rete assente"))
    }

    @Test("Continuous listening: a failure shows its reason; on, off and starting show nothing")
    func continuousListening() {
        #expect(reduceBar([.continuousListening(.failed("microfono occupato"))]).message
            == BarMessage(kind: .error, text: "Ascolto continuo non disponibile", detail: "microfono occupato"))
        for status in [ContinuousListeningStatus.on, .off, .starting] {
            #expect(reduceBar([.continuousListening(status)]) == BarState())
        }
    }

    @Test("Ignored speech: faint at rest with nothing else shown, a note under anything else; sanitised and bounded")
    func ignored() {
        let ignored = reduceBar([.ignoredSpeech("«accendi la luce» — non ero sicuro che parlassi con me")])
        #expect(BarContent(state: ignored) == BarContent(mark: .ignored, text: "Ignorato: «accendi la luce» — non ero sicuro che parlassi con me", emphasis: .faint))
        #expect(reduceBar([.ignoredSpeech("«due» — nessuna parola")], from: ignored).message?.text == "Ignorato: «due» — nessuna parola")
        let thinking = reduceBar([.heard("apri"), .state(.thinking)])
        func noted(_ state: BarState) -> BarState {
            var next = state
            next.overheard = "bla"
            return next
        }
        #expect(reduceBar([.ignoredSpeech("bla")], from: thinking) == noted(thinking))
        let holding = reduceBar([.state(.listening)])
        #expect(reduceBar([.ignoredSpeech("bla")], from: holding) == holding)
        let lingering = reduceBar([.heard("apri"), .state(.idle)])
        #expect(reduceBar([.ignoredSpeech("bla")], from: lingering) == noted(lingering))
        let replying = reduceBar([.spoke("Fatto.")])
        #expect(reduceBar([.ignoredSpeech("bla")], from: replying) == noted(replying))
        let kitLongest = "«\(String(repeating: "x", count: 80))…» — troppe frasi dubbie nell'ultimo minuto, lascio stare questa"
        #expect(reduceBar([.ignoredSpeech(kitLongest)]).message?.text == "Ignorato: " + kitLongest)
        let long = reduceBar([.ignoredSpeech(String(repeating: "x", count: 600))]).message?.text ?? ""
        #expect(long.count <= "Ignorato: ".count + BarReducer.maxIgnored + 1)
        #expect(reduceBar([.ignoredSpeech("a\u{202E}b\nc")]).message?.text == "Ignorato: ab⏎c")
    }
}

@Suite("Bar: holds, Esc and replies")
struct BarHoldEscapeTests {
    @Test("A cancelled hold (listening → idle, nothing heard) leaves nothing to show")
    func cancelledHold() {
        #expect(BarContent(state: reduceBar([.state(.listening), .partial("chiocc"), .state(.idle)])) == nil)
        #expect(BarContent(state: reduceBar([.state(.listening), .ignoredSpeech("bla"), .state(.idle)])) == nil)
        for event in [SessionEvent.failed("microfono occupato"), .heard("apri Safari"), .skipped("Non ho sentito nulla")] {
            #expect(BarContent(state: reduceBar([.state(.listening), event, .state(.idle)])) != nil, "\(event)")
        }
    }

    @Test("Cancelled during a background task: back to the task's line")
    func cancelledDuringBackground() {
        #expect(barContent([.state(.listening), .state(.background)])?.text == "Al lavoro in background")
        #expect(barContent([.state(.listening), .heard("x"), .state(.background)])?.text == "In background")
    }

    @Test("Esc closes the reply (a question too) and, at rest, the rest of the turn; warnings stay")
    func escape() {
        let question = reduceBar([.heard("apri il file"), .spoke("Quale file?"), .state(.idle)])
        #expect(BarContent(state: reduceBar([.escapePressed], from: question)) == nil)
        let running = reduceBar([.heard("cerca"), .state(.thinking), .replyPartial("Cerco")])
        let afterEsc = reduceBar([.escapePressed], from: running)
        #expect(afterEsc.message == nil)
        #expect(afterEsc.utterance == "«cerca»")              // the turn goes on
        let warning = reduceBar([.failed("Manca la chiave API")])
        #expect(reduceBar([.escapePressed], from: warning) == warning)
        #expect(reduceBar([.escapePressed]) == BarState())
    }

    @Test("Replies: sanitised, line breaks kept; an empty one changes nothing; Kit's live line replaces itself")
    func replies() {
        #expect(reduceBar([.spoke("Riga uno\nRiga\u{202E} due\n\n\n\nRiga tre\n")]).message?.text == "Riga uno\nRiga due\n\nRiga tre")
        #expect(reduceBar([.spoke("  \n \u{202E} ")]) == BarState())
        let live = reduceBar([.replyPartial("Apro"), .replyPartial("Apro Safari")])
        #expect(live.message == BarMessage(kind: .partial, text: "Apro Safari"))
        #expect(reduceBar([.replyPartial("")], from: live).message == nil)
        let finished = reduceBar([.spoke("Ecco.")])
        #expect(reduceBar([.replyPartial("")], from: finished).message == finished.message)
        #expect(BarReducer.looksLikeQuestion("Quale? "))
        #expect(!BarReducer.looksLikeQuestion("Fatto."))
    }
}

@Suite("Bar: the state mark")
struct BarMarkTests {
    @Test("One symbol and one colour per state, readable without the text")
    func marks() {
        #expect(BarContent.Mark.listening.tint == .blue)
        #expect(BarContent.Mark.thinking.tint == .purple)
        #expect(BarContent.Mark.acting.tint == .indigo)
        #expect(BarContent.Mark.reply.tint == .green)
        #expect(BarContent.Mark.warning.tint == .orange)
        #expect(BarContent.Mark.error.tint == .red)
        let working: [BarContent.Mark] = [.listening, .thinking, .acting, .reply, .warning, .error]
        #expect(Set(working.map(\.symbolName)).count == working.count)
        #expect(Set(working.map { "\($0.tint)" }).count == working.count)
        for mark in BarContent.Mark.allCases { #expect(!mark.name.isEmpty) }
    }

    @Test("Precedence: an error or warning wins, then the session's activity, then the reply; ✓ for a finished action")
    func precedence() {
        #expect(barContent([.heard("x"), .state(.thinking), .failed("y")])?.mark == .error)
        #expect(barContent([.heard("x"), .state(.thinking), .replyPartial("y")])?.mark == .thinking)
        let done = barContent([.heard("x"), .state(.acting), .willPerform(.open(app: "Safari"), frame: nil),
                               .performed(.open(app: "Safari"), .ok), .state(.idle)], mode: .act)
        #expect(done?.mark == .done)
        #expect(done?.actionDone == true)
    }
}
