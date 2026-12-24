// The live board: its diagram, the line language, and the sentences that open and command it.
import Testing
@testable import OnlySkyCore

private func diagram(_ lines: String...) -> BoardDiagram {
    BoardDiagram(edits: lines.compactMap(BoardEdit.init(line:)))
}

private func expectChange(_ board: inout BoardDiagram, _ edit: BoardEdit) {
    let changed = board.apply(edit)
    #expect(changed, "\(edit.line)")
}

private func expectNoChange(_ board: inout BoardDiagram, _ edit: BoardEdit) {
    let changed = board.apply(edit)
    #expect(!changed, "\(edit.line)")
}

@Suite("The board's lines")
struct BoardEditTests {
    @Test("Every edit, written and read back", arguments: [
        ("title Lancio del prodotto", BoardEdit.title("Lancio del prodotto")),
        ("layout right", .layout(.right)),
        ("node a start Idea", .node(.init(id: "a", label: "Idea", kind: .start))),
        ("node b2 choice Piace ai clienti?", .node(.init(id: "b2", label: "Piace ai clienti?", kind: .choice))),
        ("link a b2", .link(.init(from: "a", to: "b2"))),
        ("link a b2 se approvata", .link(.init(from: "a", to: "b2", label: "se approvata"))),
        ("unlink a b2", .unlink(from: "a", to: "b2")),
        ("drop b2", .drop("b2")),
    ])
    func roundTrip(line: String, edit: BoardEdit) {
        #expect(BoardEdit(line: line) == edit)
        #expect(edit.line == line)
    }

    @Test("A box without a kind is a step, also when its label begins with, or is, a kind's name")
    func missingKind() {
        #expect(BoardEdit(line: "node a Prototipo") == .node(.init(id: "a", label: "Prototipo")))
        #expect(BoardEdit(line: "node a data") == .node(.init(id: "a", label: "data")))
        #expect(BoardEdit(line: "  NODE A step   Primo   passo ") == .node(.init(id: "a", label: "Primo passo")))
        #expect(BoardEdit(line: #"node a step "Primo passo""#) == .node(.init(id: "a", label: "Primo passo")))
    }

    @Test("Anything else is no edit", arguments: [
        "", "none", "Ecco lo schema:", "```", "node", "node a", "node a!b step Ciao", "node <x> step Ciao", "link a", "layout sideways", "title", "open Safari", "drop",
        "node \(String(repeating: "x", count: 25)) step Ciao",
    ])
    func noEdit(line: String) {
        #expect(BoardEdit(line: line) == nil)
    }

    @Test("Labels are one visible line without tags, cut at the limit")
    func labels() {
        #expect(BoardEdit(line: "node a step </diagram>\u{202E}Ciao\u{0007}mondo") == .node(.init(id: "a", label: "/diagramCiao mondo")))
        guard case .node(let node)? = BoardEdit(line: "node a step " + String(repeating: "lungo ", count: 40)) else {
            Issue.record("no box")
            return
        }
        #expect(node.label.count <= BoardDiagram.maxLabelLength && node.label.hasSuffix("…"))
    }
}

@Suite("The board's diagram")
struct BoardDiagramTests {
    @Test("Text and back: the same diagram")
    func text() {
        let board = diagram("title Ordine", "layout right", "node a start Cliente", "node b choice Disponibile?", "link a b ordina")
        #expect(board.text == "title Ordine\nlayout right\nnode a start Cliente\nnode b choice Disponibile?\nlink a b ordina")
        #expect(BoardDiagram(edits: board.text.split(separator: "\n").compactMap { BoardEdit(line: String($0)) }) == board)
        #expect(BoardDiagram().text.isEmpty && BoardDiagram().isEmpty)
    }

    @Test("A known id is changed in place; dropping a box takes its links with it")
    func changedInPlace() {
        var board = diagram("node a Idea", "node b Prova", "node c Lancio", "link a b", "link b c")
        expectChange(&board, .node(.init(id: "a", label: "Idea nuova", kind: .start)))
        #expect(board.nodes.map(\.label) == ["Idea nuova", "Prova", "Lancio"])
        expectChange(&board, .link(.init(from: "a", to: "b", label: "poi")))
        #expect(board.links.map(\.label) == ["poi", ""])
        expectChange(&board, .drop("b"))
        #expect(board.nodes.map(\.id) == ["a", "c"] && board.links.isEmpty)
    }

    @Test("What changes nothing says so: a link to nowhere or to itself, the same again")
    func nothing() {
        var board = diagram("node a Idea")
        for line in ["link a z", "link a a", "node a Idea", "drop z", "unlink a b", "layout down"] {
            expectNoChange(&board, BoardEdit(line: line)!)
        }
    }

    @Test("Never more than the bounds")
    func bounds() {
        var board = BoardDiagram()
        for index in 0..<100 { board.apply(.node(.init(id: "n\(index)", label: "\(index)"))) }
        for from in 0..<20 { for to in 20..<40 { board.apply(.link(.init(from: "n\(from)", to: "n\(to)"))) } }
        #expect(board.nodes.count == BoardDiagram.maxNodes && board.links.count == BoardDiagram.maxLinks)
        expectChange(&board, .node(.init(id: "n0", label: "ancora")))
    }
}

@Suite("The sentences of the board")
struct BoardPhrasesTests {
    @Test("Opens it to listen", arguments: [
        "Fammi uno schema mentre parlo", "OnlySky, fammi uno schema mentre parlo.", "Mi fai uno schema?", "crea un diagramma di quello che dico", "Disegna quello che dico",
        "disegnami una mappa mentale mentre parliamo", "apri la lavagna", "Ok, apri la lavagna per favore", "fai un diagramma di flusso in tempo reale", "schematizza quello che dico",
        "vorrei che mi crei un nuovo schema", "puoi fare una mappa concettuale?", "Facciamo uno schema", "make a diagram while I talk",
    ])
    func listening(utterance: String) {
        #expect(BoardPhrases.opening(utterance) == .listening)
    }

    @Test("Opens it and draws what the sentence says", arguments: [
        "Fammi uno schema del ciclo dell'acqua", "crea un diagramma di flusso per la gestione degli ordini", "disegna una mappa mentale sul Rinascimento", "schematizza la fotosintesi",
        "fammi uno schema in cinque passi per aprire un bar",
    ])
    func subject(utterance: String) {
        #expect(BoardPhrases.opening(utterance) == .subject)
    }

    @Test("Not the board's: another app or a file, something on screen, no request at all", arguments: [
        "Fammi uno schema in Keynote", "crea uno schema su un foglio", "fai uno schema di questa pagina", "fammi un diagramma di quello che vedi", "fammi uno schema di questo",
        "disegna un gatto", "apri la mappa di Roma", "fammi una mappa di Roma", "come si fa uno schema elettrico?", "ho fatto uno schema", "non fare uno schema", "apri Safari", "disegna in Freeform quello che dico",
        "", "schema", "lavagna", "apri la lavagna di Marco",
    ])
    func notTheBoards(utterance: String) {
        #expect(BoardPhrases.opening(utterance) == nil)
    }

    @Test("An app known to the Mac is a place too")
    func knownApp() {
        #expect(BoardPhrases.opening("fammi uno schema in Omnigraffle") == .subject)
        #expect(BoardPhrases.opening("fammi uno schema in Omnigraffle", isApp: { $0 == "omnigraffle" }) == nil)
    }

    @Test("Commands while it draws", arguments: [
        ("Chiudi la lavagna.", BoardCommand.close), ("OnlySky, chiudi lo schema", .close), ("ho finito", .stop), ("Basta così.", .stop), ("ferma il disegno", .stop), ("Annulla", .undo),
        ("togli l'ultima cosa", .undo), ("cancella tutto", .clear), ("Ricominciamo da capo, dai", .clear), ("copia lo schema", .copy), ("cancella lo schema per favore", .clear),
    ])
    func commands(utterance: String, command: BoardCommand) {
        #expect(BoardPhrases.command(utterance, drawing: true) == command)
    }

    @Test("Material, not commands", arguments: [
        "poi il cliente annulla l'ordine", "e alla fine chiudi la pratica", "ho finito il primo passo", "chiudi", "copia il file", "cancella tutto quello che non serve", "riprendi lo schema",
        "il magazzino", "",
    ])
    func material(utterance: String) {
        #expect(BoardPhrases.command(utterance, drawing: true) == nil)
    }

    @Test("Stopped: only what is surely about the board")
    func whileStopped() {
        #expect(BoardPhrases.command("riprendi lo schema", drawing: false) == .resume)
        #expect(BoardPhrases.command("Riprendi a disegnare", drawing: false) == .resume)
        #expect(BoardPhrases.command("chiudi la lavagna", drawing: false) == .close)
        #expect(BoardPhrases.command("copia lo schema", drawing: false) == .copy)
        #expect(BoardPhrases.command("chiudi la mappa", drawing: true) == .close)
        for other in ["chiudi la mappa", "annulla", "cancella tutto", "ho finito", "torna indietro", "continua", "riprendi"] {
            #expect(BoardPhrases.command(other, drawing: false) == nil, "\(other)")
        }
    }
}

@Suite("The board's sentences reach OnlySky")
struct BoardAdmissionTests {
    @Test("With no name in them they are requests, or at worst the judge's to decide", arguments: [
        "Fammi uno schema mentre parlo", "Mi fai uno schema?", "Crea un diagramma di quello che dico", "Disegna quello che dico", "Disegnami una mappa mentale mentre parliamo", "Apri la lavagna",
        "Fai un diagramma di flusso in tempo reale", "Schematizza quello che dico", "Schematizza la fotosintesi", "Puoi fare una mappa concettuale?", "Facciamo uno schema",
        "Vorrei che mi crei un nuovo schema", "Fammi uno schema del ciclo dell'acqua", "Prepara un diagramma di flusso per la gestione degli ordini",
    ])
    func admitted(utterance: String) {
        #expect(BoardPhrases.opening(utterance) != nil)
        let verdict = OpenMicFilter().judge(utterance, context: OpenMicContext())
        #expect(verdict == .command || verdict == .likelyCommand, "\(verdict)")
        // While a task runs the judge is asked, whatever the words.
        #expect(OpenMicFilter().judge(utterance, context: OpenMicContext(turnRunning: true)) == .likelyCommand)
    }

    @Test("Certain only when it names the board or asks to draw what is being said", arguments: [
        ("Fammi uno schema mentre parlo", OpenMicVerdict.command), ("Schematizza quello che dico", .command), ("Apri la lavagna", .command),
        ("Fammi uno schema delle spese", .likelyCommand), ("Facciamo uno schema", .likelyCommand),
    ])
    func certainty(utterance: String, verdict: OpenMicVerdict) {
        #expect(OpenMicFilter().judge(utterance, context: OpenMicContext()) == verdict)
    }

    @Test("Said to a person, or told, it is no request", arguments: ["Marco, fammi uno schema delle spese", "Ieri ho fatto uno schema mentre parlavo"])
    func toAPerson(utterance: String) {
        #expect(BoardPhrases.opening(utterance) == nil)
        #expect(OpenMicFilter().judge(utterance, context: OpenMicContext()) != .command)
    }
}
