// OnlySkyCore — where OnlySky writes and how big, in the owner's words («spostati in alto a destra», «le risposte più grandi»).
//
// A sentence is one only when every word of it is of this small vocabulary and it is about OnlySky itself: a verb said to it («spostati»)
// or its replies («le risposte»). One word of anything else (a window, a title, an app, a person) and it is a request like any other.

public enum BarCommand: Equatable, Hashable, Sendable {
    public enum Row: Equatable, Hashable, Sendable { case top, bottom }
    public enum Side: Equatable, Hashable, Sendable { case left, centre, right }
    /// What is not said stays as it is.
    case move(row: Row?, side: Side?)
    /// «Spostati»: somewhere else.
    case aside
    /// «Resta lì»: where it is now, from now on.
    case stay
    /// Where it hides least, as when nothing was ever asked.
    case automatic
    /// «Torna al tuo posto»: where it was before «spostati».
    case back
    case bigger, smaller, standardSize
}

public enum BarPhrases {
    /// What `utterance` asks of the bar, in order; empty when it is about anything else.
    public static func commands(_ utterance: String) -> [BarCommand] {
        let all = TextNormalizer.words(utterance)
        if let english = EnglishBar.commands(all) { return english }
        guard !EnglishOwnWords.isOfTheSpeaker(all) else { return [] }
        let words = BoardPhrases.withoutCourtesy(all)
        guard !words.isEmpty, words.count <= maxWords else { return [] }
        let text = " " + words.joined(separator: " ") + " "
        // «Mi», «voglio» are among the words of courtesy.
        if covering.contains(where: { (" " + all.joined(separator: " ") + " ").contains(" \($0) ") }), all.allSatisfy(coveredWords.contains) { return [.aside] }
        if let hard = hardToRead.first(where: { text.hasPrefix(" \($0) ") }) {
            let rest = words.dropFirst(hard.split(separator: " ").count)
            guard rest.allSatisfy({ fillers.contains($0) || replies.contains($0) }), hard.hasSuffix("ti") || hard.contains(" ti ") || rest.contains(where: replies.contains) else { return [] }
            return [.bigger]
        }
        guard words.allSatisfy(vocabulary.contains) else { return [] }

        let said = Set(all)
        let itself = !said.isDisjoint(with: toItself) || text.contains(" ti metti ")
        let itsReplies = !said.isDisjoint(with: replies) || (!said.isDisjoint(with: its) && !said.isDisjoint(with: owned))
        let asBefore = text.contains(" come prima ")
        let goesBack = text.contains(" al tuo posto ")
        guard itself || itsReplies || goesBack else { return [] }

        var commands: [BarCommand] = []
        if goesBack {
            commands.append(.back)
        } else if asBefore || automatic.contains(where: { text.contains(" \($0) ") }) {
            commands.append(.automatic)
        } else {
            let rows = Set(words.compactMap { rowWords[$0] })
            // «Togliti di mezzo» is no place.
            let sides = Set(words.compactMap { $0 == "mezzo" && text.contains(" di mezzo ") ? nil : sideWords[$0] })
            guard rows.count < 2, sides.count < 2 else { return [] }
            if rows.first != nil || sides.first != nil {
                guard itself || (!said.isDisjoint(with: placing) && placesReplies(said, isCorner: rows.first != nil && sides.first != nil)) else { return [] }
                commands.append(.move(row: rows.first, side: sides.first))
            } else if !said.isDisjoint(with: staying) {
                if there.contains(where: { text.contains(" \($0) ") }) { commands.append(.stay) }
            }
        }
        let grows = !said.isDisjoint(with: enlarging) || (said.contains("piu") && !said.isDisjoint(with: big)) || !said.isDisjoint(with: ["bigger", "larger"])
        let shrinks = !said.isDisjoint(with: reducing) || (said.contains("piu") && !said.isDisjoint(with: small))
            || (said.contains("meno") && !said.isDisjoint(with: big)) || said.contains("smaller")
        guard !(grows && shrinks) else { return [] }
        if grows { commands.append(.bigger) }
        if shrinks { commands.append(.smaller) }
        if asBefore || text.contains(" normale ") || text.contains(" normali ") { commands.append(.standardSize) }
        if commands.isEmpty, !said.isDisjoint(with: leaving) { return [.aside] }
        return commands
    }

    /// Nobody says it to a person: its replies are named, or the very corner. The others («spostati») need its name or an open conversation.
    public static func isUnmistakable(_ utterance: String) -> Bool {
        let commands = commands(utterance)
        guard !commands.isEmpty else { return false }
        let said = Set(TextNormalizer.words(utterance))
        if !said.isDisjoint(with: replies), !said.isDisjoint(with: its) { return true }
        return commands.contains { command in
            switch command {
            case .move(let row, let side): row != nil && side != nil
            default: !said.isDisjoint(with: manyReplies)
            }
        }
    }

    /// «Le tue risposte», «voglio le risposte in alto», «sposta la risposta…», a corner or the screen: where it writes. «Scrivi la risposta sotto»,
    /// «metti la risposta in fondo» are said of a form or a letter.
    private static func placesReplies(_ said: Set<String>, isCorner: Bool) -> Bool {
        if isCorner || !said.isDisjoint(with: its) || !said.isDisjoint(with: ["schermo", "angolo", "screen", "corner"]) { return true }
        if !said.isDisjoint(with: ["sotto", "sopra"]) { return false }
        return !said.isDisjoint(with: manyReplies) || !said.isDisjoint(with: ["sposta", "spostami", "spostare", "spostala", "move"])
    }

    // MARK: - Words

    private static let maxWords = 14
    private static let covering = ["mi copri", "mi stai coprendo", "stai coprendo", "mi nascondi"]
    /// «Non riesco a leggere…»: only with what is read being its replies.
    private static let hardToRead = [
        "non riesco a leggerti", "non riesco a leggere", "non ti leggo", "non leggo", "faccio fatica a leggerti", "faccio fatica a leggere", "non si leggono", "non si legge",
    ]

    /// Said to it: «spostati», «che ti metti».
    private static let leaving: Set<String> = ["spostati", "spostarti", "sposti", "togliti", "toglierti", "levati", "levarti"]
    private static let staying: Set<String> = ["resta", "restare", "rimani", "rimanere", "stai", "stare", "stay"]
    private static let toItself: Set<String> = leaving.union(staying).union([
        "mettiti", "metterti", "posizionati", "posizionarti", "piazzati", "piazzarti", "sistemati", "sistemarti", "ingranditi", "ingrandisciti",
        "ingrandirti", "rimpicciolisciti", "rimpicciolirti", "fatti", "farti", "diventa", "yourself",
    ])
    private static let manyReplies: Set<String> = ["risposte", "replies", "answers", "responses"]
    private static let replies: Set<String> = manyReplies.union(["risposta", "reply", "answer", "response"])
    /// Its own only when it is said to be: any app has a bar.
    private static let owned: Set<String> = ["barra", "grandezza", "riquadro", "finestrella", "finestra", "scritta", "scritte", "testo", "testi", "bar", "text", "messaggi"]
    private static let its: Set<String> = ["tua", "tue", "tuo", "tuoi", "your"]
    private static let placing: Set<String> = [
        "metti", "mettimi", "mettere", "mettila", "mettile", "mettilo", "rimetti", "sposta", "spostami", "spostare", "spostala", "spostale", "scrivi", "scrivimi", "scrivile", "scrivere",
        "mostra", "mostrami", "mostrale", "tieni", "tienile", "tienila", "posiziona", "voglio", "vorrei", "preferisco", "put", "move", "show", "keep",
    ]
    private static let enlarging: Set<String> = ["ingrandisci", "ingrandire", "ingrandiscile", "ingrandiscila", "ingranditi", "ingrandisciti", "ingrandirti"]
    private static let reducing: Set<String> = ["rimpicciolisci", "rimpicciolire", "rimpiccioliscile", "rimpiccioliscila", "rimpicciolisciti", "rimpicciolirti"]
    private static let big: Set<String> = ["grande", "grandi", "grosso", "grossa", "grossi", "grosse"]
    private static let small: Set<String> = ["piccolo", "piccola", "piccoli", "piccole"]
    private static let rowWords: [String: BarCommand.Row] = [
        "alto": .top, "cima": .top, "sopra": .top, "top": .top, "basso": .bottom, "fondo": .bottom, "sotto": .bottom, "bottom": .bottom,
    ]
    private static let sideWords: [String: BarCommand.Side] = [
        "destra": .right, "right": .right, "sinistra": .left, "left": .left, "centro": .centre, "mezzo": .centre, "centre": .centre, "center": .centre, "middle": .centre,
    ]
    private static let automatic = [
        "dove vuoi", "dove preferisci", "dove metterti", "dove metterle", "in automatico", "automatico", "automaticamente", "dove serve",
    ]
    private static let there = ["li", "la", "qui", "qua", "dove sei", "dove stai", "ferma li", "there", "here"]
    private static let fillers: Set<String> = [
        "a", "ad", "al", "allo", "alla", "in", "nel", "nell", "nella", "di", "da", "del", "dello", "della", "delle", "il", "lo", "la", "le", "l", "i", "un", "una", "po", "pochino",
        "attimo", "attimino", "momento", "poco", "sempre", "d", "ora", "poi", "adesso", "e", "ed", "che", "ti", "mi", "tu", "per", "favore", "bene", "molto", "ancora", "li", "qui", "qua",
        "angolo", "lato", "schermo", "sullo", "bordo", "dove", "sei", "stai", "vuoi", "preferisci", "serve", "scegli", "decidi", "come", "prima", "torna", "alla", "grandezza", "dimensione",
        "normale", "normali", "piu", "meno", "the", "to", "at", "on", "of", "my", "screen", "corner", "make", "please", "from", "now", "always", "and", "it",
        "automatico", "automaticamente", "posto", "metterle", "tutte", "tutta", "sono", "si",
    ]
    /// What it can cover: «mi copri il testo», not «mi copri il turno».
    private static let coveredWords: Set<String> = vocabulary.union([
        "copri", "stai", "nascondi", "onlysky", "only", "sky", "scusa", "guarda", "ma", "perche", "non", "vedo", "quello", "sto", "stavo", "leggendo", "scrivendo", "guardando", "facendo", "tutto",
        "pagina", "pulsante", "pulsanti", "bottone", "campo", "menu", "foto", "immagine", "video", "vista", "visuale", "titolo", "cosa", "qualcosa",
    ])
    private static let vocabulary: Set<String> = fillers.union(toItself).union(replies).union(owned).union(its).union(placing).union(enlarging).union(reducing)
        .union(big).union(small).union(rowWords.keys).union(sideWords.keys)
        .union(["rendi", "rendile", "rendere", "fai", "fare", "falle", "fammi", "bigger", "larger", "smaller", "coprendo"])
}
