// Conversation and mid-task speech: the open microphone filter in context (OnlySky has just replied, a turn is
// running), questions to an assistant, approvals that are never instructions.
import Testing
@testable import OnlySkyCore

private let filter = OpenMicFilter()
private let idle = OpenMicContext()
private let talking = OpenMicContext(inConversation: true)
private let running = OpenMicContext(turnRunning: true)
private let nonAwaiting = [idle, talking, running, OpenMicContext(inConversation: true, turnRunning: true)]
private func isActionable(_ verdict: OpenMicVerdict) -> Bool { verdict == .command || verdict == .likelyCommand }

@Suite("Conversation — context and entry points")
struct OpenMicContextTests {
    /// Every transcript of the open-microphone corpus.
    static let corpus: [String] = OpenMicCommandTests.commands + OpenMicCommandTests.likelyCommands + OpenMicIgnoreTests.empty
        + OpenMicIgnoreTests.fillers + OpenMicIgnoreTests.approvals + OpenMicIgnoreTests.tooShort + OpenMicIgnoreTests.conversation
        + OpenMicUnsureTests.unsure + OpenMicConversationQuestionTests.promoted + OpenMicConversationQuestionTests.notPromoted
        + OpenMicApprovalTests.approvals + OpenMicApprovalTests.resumeAndUndo.map(\.transcript)

    @Test("the defaults are all false; judge(_:awaitingAnswer:) equals judge(_:context:) with the other flags false")
    func entryPoints() {
        #expect(OpenMicContext() == OpenMicContext(awaitingAnswer: false, inConversation: false, turnRunning: false))
        for transcript in Self.corpus {
            for awaiting in [false, true] {
                #expect(filter.judge(transcript, awaitingAnswer: awaiting) == filter.judge(transcript, context: OpenMicContext(awaitingAnswer: awaiting)),
                        "\(transcript) awaiting \(awaiting)")
            }
        }
    }
}

@Suite("Conversation — approvals are never instructions")
struct OpenMicApprovalTests {
    static let approvals: [String] = [
        "Sì", "sì sì", "No", "no no no", "Ok", "Ok, procedi", "Ok procedi", "Sì, procedi", "Va bene, vai", "Conferma", "Confermo",
        "Vai", "Vai pure", "Procedi", "Fallo", "Fai pure", "Certo", "Esatto", "Perfetto", "Non farlo", "No grazie", "OnlySky, sì",
        "Sì, grazie", "Per favore, conferma", "Yes", "Yeah", "Yep", "Sure", "Go ahead", "Proceed", "Do it", "Confirm", "Approve",
        "No thanks", "Nope", "Don't", "Not now",
    ]

    /// Words that are also real commands: the resume family (OnlySky's own «di' continua per riprendere») and Undo or
    /// cancel. Approval-like only while a turn runs; otherwise exactly the verdict they had before the conversation ruling.
    struct Fixture: Sendable, CustomTestStringConvertible {
        let transcript: String
        let idle: OpenMicVerdict
        var testDescription: String { transcript }
    }
    static let resumeAndUndo: [Fixture] = [
        Fixture(transcript: "Continua", idle: .likelyCommand), Fixture(transcript: "Continua pure", idle: .likelyCommand),
        Fixture(transcript: "Ok, continua", idle: .likelyCommand), Fixture(transcript: "Prosegui", idle: .likelyCommand),
        Fixture(transcript: "Vai avanti", idle: .command), Fixture(transcript: "Continue", idle: .likelyCommand),
        Fixture(transcript: "Go on", idle: .likelyCommand), Fixture(transcript: "Annulla", idle: .command),
        Fixture(transcript: "Annulla.", idle: .command), Fixture(transcript: "Cancel", idle: .likelyCommand),
        Fixture(transcript: "Sì, continua", idle: .likelyCommand), Fixture(transcript: "OnlySky, continua", idle: .command),
    ]

    @Test("pure approvals are ignored with their own reason in every context but awaitingAnswer", arguments: approvals)
    func neverActionable(_ transcript: String) {
        for context in nonAwaiting {
            let verdict = filter.judge(transcript, context: context)
            #expect(verdict == .ignore(.approvalLike), "\(transcript) in \(context) → \(verdict)")
            #expect(!isActionable(verdict))
        }
    }

    @Test("resume and undo words are approval-like only while a turn runs; idle they keep their old verdict, in conversation those about OnlySky's own work are certain",
          arguments: resumeAndUndo)
    func resumeAndUndoWords(_ fixture: Fixture) {
        #expect(filter.judge(fixture.transcript, context: idle) == fixture.idle, "\(fixture.transcript)")
        let imperative = ["continua", "prosegui", "go on"].contains { fixture.transcript.lowercased().contains($0) }
        #expect(filter.judge(fixture.transcript, context: talking) == (imperative ? .command : fixture.idle), "\(fixture.transcript)")
        for context in [running, OpenMicContext(inConversation: true, turnRunning: true)] {
            let verdict = filter.judge(fixture.transcript, context: context)
            #expect(verdict == .ignore(.approvalLike), "\(fixture.transcript) in \(context) → \(verdict)")
        }
    }

    @Test("while a turn runs, no approval of either list is ever command or likely")
    func neverActionableWhileRunning() {
        for transcript in Self.approvals + Self.resumeAndUndo.map(\.transcript) {
            for context in [running, OpenMicContext(inConversation: true, turnRunning: true)] {
                #expect(!isActionable(filter.judge(transcript, context: context)), "\(transcript) in \(context)")
            }
        }
    }

    @Test("OnlySky's resume word works after an early stop: «continua» is heard when nothing runs")
    func resumeWord() {
        #expect(filter.judge("continua", context: idle) == .likelyCommand)
        #expect(filter.judge("Continua", context: talking) == .command)
        #expect(filter.judge("Annulla", context: idle) == .command)
        #expect(InstantGrammar().match("Annulla") != nil)
    }

    @Test("approvals with something more are judged normally")
    func notWholeApprovals() {
        #expect(filter.judge("Sì, apri la mail", context: idle) == .likelyCommand)
        #expect(filter.judge("No, chiudi quella", context: idle) == .likelyCommand)
        #expect(filter.judge("Vai su YouTube", context: idle) == .likelyCommand)
        #expect(filter.judge("no, l'altro", context: running) == .likelyCommand)
    }

    @Test("awaitingAnswer keeps answering: OnlySky's own question is not a confirmation")
    func awaiting() {
        let asked = OpenMicContext(awaitingAnswer: true, inConversation: true, turnRunning: true)
        #expect(filter.judge("Sì", context: asked) == .command)
        #expect(filter.judge("No", context: OpenMicContext(awaitingAnswer: true)) == .command)
    }

    @Test("stop words still stop: isStop stays the source of truth, and annulla stops only while running")
    func stops() {
        let grammar = InstantGrammar()
        #expect(grammar.isStop("Annulla", whileRunning: true))
        #expect(!grammar.isStop("Annulla", whileRunning: false))
        for context in nonAwaiting {
            #expect(filter.judge("Basta!", context: context) == .command, "\(context)")
            #expect(filter.judge("Fermati", context: context) == .command, "\(context)")
        }
    }
}

@Suite("Conversation — questions to an assistant")
struct OpenMicConversationQuestionTests {
    static let promoted: [String] = [
        "Secondo te quale conviene?", "Quanto costa quello a destra?", "Che ore sono?", "Perché non funziona?",
        "Come si cambia la password?", "Qual è il prezzo?", "Questo è quello giusto?", "Tu che ne pensi?", "Sai chi l'ha scritto?",
        "Secondo te è caro", "What do you think?", "What time is it?", "Why doesn't this work?", "Is this the right one?",
        "How much is the one on the right?", "Do you know who wrote this?",
    ]
    static let alreadyCommands: [String] = [
        "Mi spieghi questo errore?", "Riassumimelo", "Can you explain this error?", "Cosa c'è scritto qui?",
        "OnlySky, che ore sono?", "OnlySky, secondo te è caro?", "Ehi OnlySky, cosa vedi?", "OnlySky, ieri ho visto un sito",
    ]
    static let notPromoted: [String] = [
        "Marco, hai visto le chiavi?", "Marco, dove sono le chiavi?", "Mamma, cosa c'è per cena?", "Lui ha detto che viene?",
        "Dove sei?", "Google, che tempo fa?", "Hai visto la partita ieri?", "Il file è stato salvato?", "Domani c'è la riunione?",
        "Ciao Marco, come va il lavoro?", "Sai chi ho visto ieri?", "Che fai stasera?", "What do you want for dinner?", "Chi è?",
        "Where are you?",
    ]

    @Test("questions and opinion requests aimed at an assistant are at least likely", arguments: promoted)
    func isPromoted(_ transcript: String) {
        #expect(filter.judge(transcript, context: idle) == .likelyCommand, "\(transcript)")
    }

    @Test("OnlySky's name, polite asks and first-person verbs stay certain", arguments: alreadyCommands)
    func isCommand(_ transcript: String) {
        #expect(filter.judge(transcript, context: idle) == .command, "\(transcript)")
    }

    @Test("questions plainly aimed at someone else, phone talk and narration are not promoted", arguments: notPromoted)
    func isNotPromoted(_ transcript: String) {
        #expect(!isActionable(filter.judge(transcript, context: idle)), "\(transcript)")
    }

    @Test("phone talk stays conversation; greetings and small talk are doubtful")
    func phone() {
        for transcript in ["Pronto, chi parla?", "Ci sentiamo dopo.", "Talk to you later."] {
            #expect(filter.judge(transcript, context: idle) == .ignore(.notARequest), "\(transcript)")
        }
        for transcript in ["Ciao, come stai?", "How are you?"] {
            #expect(filter.judge(transcript, context: idle) == .unsure, "\(transcript)")
        }
    }
}

@Suite("Conversation — the window after a reply")
struct OpenMicConversationWindowTests {
    @Test("follow-ups without a command verb are heard", arguments: [
        "e quello sotto?", "ok, allora aprilo", "Perché?", "E quindi?", "E poi?", "non mi piace", "e in inglese?", "Davvero non c'è altro?",
        "Amazon?", "il secondo", "quello più economico", "And the one below?", "Why?",
    ])
    func followUps(_ transcript: String) {
        let verdict = filter.judge(transcript, context: talking)
        #expect(isActionable(verdict), "\(transcript) → \(verdict)")
        // None names a thing of the Mac: never certain.
        #expect(verdict == .likelyCommand, "\(transcript) → \(verdict)")
    }

    @Test("acknowledgements alone never start a turn", arguments: ["Grazie", "Ah", "Capito", "Ho capito, grazie", "Interessante", "Got it", "I see", "Mm", "Grazie mille", "Ah, ecco"])
    func acknowledgements(_ transcript: String) {
        #expect(filter.judge(transcript, context: talking) == .ignore(.acknowledgement), "\(transcript)")
    }

    @Test("ok and va bene are approvals, in conversation too")
    func okIsApproval() {
        #expect(filter.judge("ok", context: talking) == .ignore(.approvalLike))
        #expect(filter.judge("Va bene", context: talking) == .ignore(.approvalLike))
    }

    @Test("noise, phone talk and lone words stay ignored; a question to another person is not promoted")
    func stillIgnored() {
        #expect(filter.judge("Sottotitoli a cura di QTSS", context: talking) == .ignore(.filler))
        #expect(filter.judge("Pronto?", context: talking) == .ignore(.notARequest))
        #expect(filter.judge("Ci vediamo domani.", context: talking) == .ignore(.notARequest))
        #expect(filter.judge("Amazon", context: talking) == .ignore(.tooShort))
        #expect(filter.judge("Marco, e quello?", context: talking) == .unsure)
        #expect(filter.judge("OnlySky, e quello?", context: talking) == .command)
    }
}

@Suite("Conversation — speech while a turn is running")
struct OpenMicRunningTurnTests {
    @Test("corrections, additions and verb-first sentences are likely instructions for the running task", arguments: [
        "no, l'altro", "Non quello, il secondo", "anche in inglese", "invece cerca su eBay", "Aspetta, prima chiudi la mail",
        "solo quelli di oggi", "la seconda", "quello più economico", "poi salvalo", "cerca anche su Amazon", "Scorri giù",
        "Puoi aprire anche la seconda?", "Actually, search on eBay", "No, the other one", "Also in English", "aspetta", "un attimo",
        "Wait", "Cosa vedi?",
    ])
    func corrections(_ transcript: String) {
        #expect(filter.judge(transcript, context: running) == .likelyCommand, "\(transcript)")
    }

    @Test("the OnlySky form is certain")
    func named() {
        #expect(filter.judge("OnlySky, l'altro", context: running) == .command)
        #expect(filter.judge("OnlySky, anche in inglese", context: running) == .command)
    }

    @Test("approvals are not instructions; stop words still stop")
    func approvalsAndStops() {
        for transcript in ["sì", "conferma", "vai", "ok procedi", "no", "annulla"] {
            #expect(filter.judge(transcript, context: running) == .ignore(.approvalLike), "\(transcript)")
        }
        #expect(filter.judge("basta", context: running) == .command)
        #expect(InstantGrammar().isStop("annulla", whileRunning: true))
    }

    @Test("other speech in the room is judged as today")
    func roomChatter() {
        #expect(filter.judge("Ieri sono andato al mare con Luca.", context: running) == .ignore(.notARequest))
        #expect(filter.judge("Il volume è troppo alto", context: running) == .unsure)
        #expect(filter.judge("Grazie a tutti.", context: running) == .ignore(.filler))
        #expect(filter.judge("Mm.", context: running) == .ignore(.filler))
        #expect(filter.judge("Amazon", context: running) == .ignore(.tooShort))
        #expect(filter.judge("Marco, l'altro", context: running) == .unsure)
        let long = OpenMicIgnoreTests.conversation.last!
        #expect(filter.judge(long, context: running) == .ignore(.notARequest))
    }

    @Test("isPauseRequest tells pause-like words apart")
    func pause() {
        for transcript in ["aspetta", "Aspetta un attimo.", "un momento", "Wait", "Hold on", "Per favore, aspetta", "Un attimo!"] {
            #expect(filter.isPauseRequest(transcript), "\(transcript)")
        }
        for transcript in ["aspetta che arrivi Marco", "basta", "fermati", "Aspetta, prima chiudi la mail", "sì", ""] {
            #expect(!filter.isPauseRequest(transcript), "\(transcript)")
        }
    }
}
