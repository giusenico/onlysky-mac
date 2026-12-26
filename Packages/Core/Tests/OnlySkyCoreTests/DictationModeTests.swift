// A dictation that goes on: what starts and ends it, what is an order in it and what is text, spaces and capitals, where it may write.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

@Suite("Dictation — its words")
struct DictationPhrasesTests {
    @Test("Whole sentences that start it, in both languages", arguments: [
        "Inizia a dettare.", "OnlySky, inizia a dettare", "comincia la dettatura", "Ok, scrivi sotto dettatura.", "scrivi quello che dico", "OnlySky, dettatura.",
        "Start dictating.", "OnlySky, start dictation please", "type what I say", "I want to dictate.",
    ])
    func starts(sentence: String) {
        #expect(DictationPhrases.opening(sentence) == "", "\(sentence)")
    }

    @Test("With the first words to write in the same breath", arguments: [
        ("Inizia a dettare: caro Marco, ti scrivo per la riunione.", "caro Marco, ti scrivo per la riunione."), ("OnlySky, start dictating. Dear Anna,", "Dear Anna,"),
    ])
    func startsWithWords(sentence: String, words: String) {
        #expect(DictationPhrases.opening(sentence) == words)
    }

    @Test("Not what only speaks of it", arguments: [
        "Dettatura.", "la dettatura non funziona", "inizia a scrivere una mail", "scrivi ciao", "ha iniziato a dettare legge", "start the car", "Dictation", "inizia a dettare legge",
    ])
    func doesNotStart(sentence: String) {
        #expect(DictationPhrases.opening(sentence) == nil, "\(sentence)")
    }

    @Test("The open microphone takes it as said to OnlySky, with no judge", arguments: [
        "Inizia a dettare.", "start dictating", "inizia a dettare: caro Marco, ti scrivo per la riunione",
    ])
    func openMic(sentence: String) {
        #expect(OpenMicFilter().judge(sentence, context: OpenMicContext()) == .command, "\(sentence)")
    }

    @Test("What ends it", arguments: ["Fine dettatura.", "OnlySky, basta dettare", "ho finito di dettare", "Stop dictating.", "end dictation", "OnlySky, stop dictation please."])
    func ends(sentence: String) {
        #expect(DictationPhrases.ends(sentence) && DictationPhrases.isOrder(sentence), "\(sentence)")
    }

    @Test("Calling OnlySky makes it a request; its name among the words does not")
    func requests() {
        #expect(DictationPhrases.isRequest("OnlySky, apri Safari") && DictationPhrases.isRequest("Ehi OnlySky, che ore sono?"))
        #expect(!DictationPhrases.isRequest("Ieri ho provato OnlySky.") && !DictationPhrases.isRequest("Ciao Marco"))
    }

    @Test("Noises are not text, thanks are", arguments: [("Sottotitoli a cura di QTSS", true), ("Mm.", true), ("Ehm…", true), ("Grazie.", false), ("Thank you.", false)])
    func noise(sentence: String, isNoise: Bool) {
        #expect(DictationPhrases.isNoise(sentence) == isNoise)
    }

    @Test("Orders alone", arguments: [
        ("A capo.", [DictatedPiece.newLine]), ("Nuovo paragrafo", [.newParagraph]), ("Cancella l'ultima parola.", [.deleteWord]), ("Cancella l'ultima frase", [.deleteSentence]),
        ("Annulla.", [.undo]), ("Virgola.", [.mark(",")]), ("Punto interrogativo", [.mark("?")]), ("Due punti", [.mark(":")]), ("Punto e virgola.", [.mark(";")]),
        ("Punto. A capo.", [.mark("."), .newLine]), ("Punto e a capo.", [.mark("."), .newLine]), ("Virgola, a capo.", [.mark(","), .newLine]),
        ("New line.", [.newLine]), ("New paragraph.", [.newParagraph]), ("Delete the last word.", [.deleteWord]), ("Scratch that.", [.deleteSentence]), ("Undo", [.undo]),
        ("Question mark.", [.mark("?")]), ("Full stop. New line.", [.mark("."), .newLine]),
    ])
    func alone(sentence: String, pieces: [DictatedPiece]) {
        #expect(DictationPhrases.pieces(in: sentence) == pieces, "\(sentence)")
        #expect(DictationPhrases.isOrder(sentence))
    }

    @Test("At the end of a sentence", arguments: [
        ("Ciao Marco virgola", [DictatedPiece.text("Ciao Marco"), .mark(",")]), ("Come stai punto interrogativo.", [.text("Come stai"), .mark("?")]),
        ("Cordiali saluti a capo.", [.text("Cordiali saluti"), .newLine]), ("Ci vediamo domani, punto, a capo.", [.text("Ci vediamo domani,"), .mark("."), .newLine]),
        ("A domani. Fine dettatura.", [.text("A domani."), .end]), ("Dear Anna comma new line", [.text("Dear Anna"), .mark(","), .newLine]),
        ("See you tomorrow. Stop dictating.", [.text("See you tomorrow."), .end]),
    ])
    func atTheEnd(sentence: String, pieces: [DictatedPiece]) {
        #expect(DictationPhrases.pieces(in: sentence) == pieces, "\(sentence)")
        #expect(!DictationPhrases.isOrder(sentence))
    }

    @Test("Line breaks among the words, where a pause stands before them", arguments: [
        ("Ciao Marco, a capo, come stai?", [DictatedPiece.text("Ciao Marco,"), .newLine, .text("come stai?")]),
        ("Ciao Marco, a capo come stai?", [.text("Ciao Marco,"), .newLine, .text("come stai?")]), ("A capo. Cordiali saluti.", [.newLine, .text("Cordiali saluti.")]),
        ("Fine del primo punto. Nuovo paragrafo. Il secondo.", [.text("Fine del primo punto."), .newParagraph, .text("Il secondo.")]),
        ("Hi Tom, new line, how are you?", [.text("Hi Tom,"), .newLine, .text("how are you?")]),
    ])
    func amongTheWords(sentence: String, pieces: [DictatedPiece]) {
        #expect(DictationPhrases.pieces(in: sentence) == pieces, "\(sentence)")
    }

    @Test("Text that only uses the same words", arguments: [
        "Siamo arrivati a quel punto.", "Il punto è che non lo so.", "Marco è a capo.", "A capo di tutto c'è lui.", "Era il secondo comma.", "It was a long period.",
        "Metti la virgola dopo il nome.", "We launched a new line of products.", "Ho cancellato l'ultima parola del testo.", "Ha detto basta.",
    ])
    func text(sentence: String) {
        #expect(DictationPhrases.pieces(in: sentence) == [.text(sentence)], "\(sentence)")
    }
}

@Suite("Dictation — the text as it grows")
struct DictatedTextTests {
    /// What stands in the field after the sentences, typed and deleted as told.
    private func written(_ sentences: String..., after before: String = "") -> String {
        var (field, text) = (before, DictatedText(after: before))
        for sentence in sentences {
            guard case .edit(let deleting, let typing) = text.apply(DictationPhrases.pieces(in: sentence)) else { continue }
            field = String(field.dropLast(deleting)) + typing
        }
        #expect(field == before + text.text)
        return field
    }

    @Test("One space between sentences, a capital after a full stop, none after a comma")
    func joins() {
        #expect(written("Ciao Marco.", "come stai?", "Io bene.") == "Ciao Marco. Come stai? Io bene.")
        #expect(written("Ciao Marco,", "Come stai?") == "Ciao Marco, come stai?")
        #expect(written("Ho chiamato", "Per la riunione.") == "Ho chiamato per la riunione.")
        #expect(written("Well,", "I'm here.") == "Well, I'm here.")
        #expect(written("Usiamo", "WhatsApp o USA Today?") == "Usiamo WhatsApp o USA Today?")
    }

    @Test("After what the field already held")
    func afterOwners() {
        #expect(written("Come stai?", after: "Ciao Marco,") == "Ciao Marco, come stai?")
        #expect(written("come stai?", after: "Ciao. ") == "Ciao. Come stai?")
        #expect(written("Ciao.", after: "") == "Ciao.")
    }

    @Test("A mark said by name takes the place of the transcriber's")
    func marks() {
        #expect(written("Ciao Marco.", "Virgola.", "Come stai", "Punto interrogativo.") == "Ciao Marco, come stai?")
        #expect(written("Ecco la lista due punti", "pane") == "Ecco la lista: pane")
    }

    @Test("A mark's name that is an ordinary phrase is text after a verb, a number that counts it or a word that makes it a thing", arguments: [
        "Abbiamo vinto due punti.", "Hanno segnato due punti.", "Vale due punti.", "Mancano due punti.", "Ne servono due punti.", "Vinciamo due punti.", "In vantaggio di due punti.",
        "Ha perso due punti", "Il tuo punto.", "It was a busy period.", "After a two week period.", "The notice period.", "Clean your colon.",
    ])
    func ordinaryPhrases(_ sentence: String) {
        #expect(DictationPhrases.pieces(in: sentence) == [.text(sentence)])
    }

    @Test("It is a mark alone, after a pause, or at the end of a sentence that asks for one", arguments: [
        ("Due punti.", "", ":"), ("Abbiamo vinto, due punti.", "Abbiamo vinto,", ":"), ("Ecco la lista due punti", "Ecco la lista", ":"), ("Il risultato due punti", "Il risultato", ":"),
        ("Gli ingredienti sono due punti", "Gli ingredienti sono", ":"), ("Telefono due punti", "Telefono", ":"), ("Ti aspetto punto", "Ti aspetto", "."),
        ("See you tomorrow period", "See you tomorrow", "."), ("Have a nice day period", "Have a nice day", "."), ("Ingredients colon", "Ingredients", ":"),
    ])
    func marksByShape(_ sentence: String, _ text: String, _ mark: String) {
        #expect(DictationPhrases.pieces(in: sentence) == (text.isEmpty ? [] : [.text(text)]) + [.mark(mark)])
    }

    @Test("Line breaks take a capital after them and no space")
    func lineBreaks() {
        #expect(written("Ciao Marco,", "A capo.", "come stai?") == "Ciao Marco,\nCome stai?")
        #expect(written("Fine.", "Nuovo paragrafo", "Poi altro.") == "Fine.\n\nPoi altro.")
    }

    @Test("The last word and the last sentence go, and «annulla» takes the last step back")
    func takingAway() {
        #expect(written("Ciao Marco Rossi.", "Cancella l'ultima parola") == "Ciao Marco")
        #expect(written("Ciao.", "Come stai oggi?", "Cancella l'ultima frase", "Tutto bene?") == "Ciao. Tutto bene?")
        #expect(written("Ciao. Come stai?", "Cancella l'ultima frase") == "Ciao.")
        #expect(written("Ciao.", "A capo", "Come stai?", "Cancella l'ultima frase") == "Ciao.\n")
        #expect(written("Ciao.", "Come stai?", "Annulla") == "Ciao.")
        #expect(written("Ciao.", "Come stai?", "Cancella l'ultima frase", "Annulla") == "Ciao. Come stai?")
        #expect(written("Ciao.", "Annulla", "Annulla") == "")
        #expect(written("Costa 3.50 euro.", "Cancella l'ultima frase") == "")
    }

    @Test("Nothing of its own left: only the word before the cursor can go")
    func nothingLeft() {
        var text = DictatedText(after: "o")
        #expect(text.apply([.deleteSentence]) == .nothing && text.apply([.undo]) == .nothing)
        #expect(text.apply([.deleteWord]) == .deleteWordBefore)
        _ = text.apply([.text("Ciao.")])
        text.restart(after: ",")
        #expect(text.text.isEmpty && text.apply([.undo]) == .unsure)
        #expect(text.apply([.text("Come va?")]) == .edit(deleting: 0, typing: " come va?"))
    }

    @Test("Once the cursor was moved the words before it are the owner's: none of them goes")
    func moved() {
        for order in [DictatedPiece.deleteWord, .deleteSentence, .undo] {
            var text = DictatedText(after: "o")
            _ = text.apply([.text("Ciao.")])
            text.restart(after: "Cara Anna,")
            #expect(text.apply([order]) == .unsure)
        }
        var text = DictatedText()
        text.restart(after: "Cara Anna,")
        #expect(text.apply([.deleteWord]) == .deleteWordBefore)
    }

    /// Dictated after `before`, then found as `there`; nil: it is not found.
    private func followed(_ sentences: [String], after before: String, there: String, strictly: Bool = false, then order: DictatedPiece = .deleteSentence) -> String? {
        var text = DictatedText(after: before)
        for sentence in sentences { _ = text.apply(DictationPhrases.pieces(in: sentence)) }
        guard text.follow(there, strictly: strictly), case .edit(let deleting, let typing) = text.apply([order]) else { return nil }
        return String(there.dropLast(deleting)) + typing
    }

    @Test("What the app made of the last words is what goes, and not one letter more")
    func corrected() {
        #expect(followed(["buon giorno a tutti."], after: "Totale 1500", there: "Totale 1500 buongiorno a tutti.") == "Totale 1500")
        #expect(followed(["Ciao.", "non so perche"], after: "", there: "Ciao. Non so perché", then: .deleteWord) == "Ciao. Non so")
        #expect(followed(["Ciao.", "teh end."], after: "", there: "Ciao. The end.", then: .undo) == "Ciao.")
        #expect(followed(["Ciao.", "Disse \"si\"."], after: "", there: "Ciao. Disse “si”.", strictly: true) == "Ciao.")
        // Put right only when the next sentence was typed: the step before it is found all the same.
        #expect(followed(["Vado a caza", "e torno."], after: "Sì. ", there: "Sì. Vado a casa e torno.", then: .undo) == "Sì. Vado a casa")
        let long = String(repeating: "Una riga di prima, lunga. ", count: 80) + "Fine del testo di prima:"
        #expect(followed(["buon giorno."], after: long, there: String((long + " buongiorno.").suffix(1_500))) == String(long.suffix(1_500 - " buongiorno.".count)))
    }

    @Test("Another text, a part of it, or the owner's words changed: not found")
    func notFound() {
        #expect(followed(["Ciao Marco."], after: "", there: "Cara Anna, ti aspetto domani alle otto.") == nil)
        #expect(followed(["Ciao Marco."], after: "Totale 1500", there: "Totale 150 ciao Marcò.") == nil)
        #expect(followed(["Ciao Marco, come stai oggi?"], after: "Totale 1500", there: "Totale 1500") == nil)
        #expect(followed(["buon giorno a tutti."], after: "", there: "Buon giorno a tutte.", strictly: true) == nil)
        #expect(followed(["Ciao."], after: "", there: "") == nil)
    }

    @Test("Only what the last sentence typed counts as typed last")
    func typedLast() {
        var text = DictatedText()
        _ = text.apply([.text("Ciao.")])
        _ = text.apply([.text("Come stai?")])
        #expect(text.typed == " Come stai?".count)
        _ = text.apply([.deleteWord])
        #expect(text.typed == " Come".count)
        _ = text.apply([.deleteSentence])
        #expect(text.typed == 0 && text.text == "Ciao.")
    }

    @Test("One space between two «scrivi …», not before punctuation nor after what leaves room")
    func join() {
        #expect(TextJoin.needsSpace(after: "o", before: "come") && TextJoin.needsSpace(after: ".", before: "Come") && TextJoin.needsSpace(after: "o", before: "(se puoi)"))
        #expect(!TextJoin.needsSpace(after: "\n", before: "come") && !TextJoin.needsSpace(after: "o", before: ", come") && !TextJoin.needsSpace(after: "'", before: "acqua"))
    }
}

@Suite("Dictation — where it may write")
struct DictationPlaceTests {
    private let gate = SafetyGate(policy: SafetyPolicy(profile: .relaxed))

    private func context(_ bundleID: String, _ app: String = "App", host: String? = nil) -> GateContext {
        GateContext(utterance: "inizia a dettare", appName: app, bundleID: bundleID, pageHost: host)
    }
    private func field(_ role: String = "AXTextArea", _ label: String = "Messaggio", secure: Bool = false) -> UIElement {
        element(1, label, role: role, secure: secure)
    }

    @Test("Not where what is written is run, or is a secret, nor with no field")
    func refused() {
        #expect(gate.dictationRefusal(into: field(), context: context("com.apple.Terminal", "Terminale")) == .terminal)
        #expect(gate.dictationRefusal(into: field("AXTextArea", "Terminal 1, zsh"), context: context("com.microsoft.VSCode", "Code")) == .terminal)
        #expect(gate.dictationRefusal(into: field("AXTextField"), context: context("com.apple.Spotlight")) == .launcher)
        #expect(gate.dictationRefusal(into: field("AXTextField", secure: true), context: context("com.apple.Safari")) == .password)
        #expect(gate.dictationRefusal(into: field(), context: context("com.1password.1password")) == .excludedApp)
        #expect(gate.dictationRefusal(into: nil, context: context("com.apple.Safari")) == .noField)
        #expect(gate.dictationRefusal(into: field("AXButton", "Invia"), context: context("com.apple.Safari")) == .noField)
        #expect(gate.dictationRefusal(into: field("AXWebArea", ""), context: context("com.apple.Safari", host: "example.com")) == .noField)
    }

    @Test("In any other text field, and in a page that is a document")
    func allowed() {
        for (role, bundleID) in [("AXTextArea", "com.apple.TextEdit"), ("AXTextField", "com.apple.Safari"), ("AXTextArea", "net.whatsapp.WhatsApp"), ("AXTextArea", "com.microsoft.VSCode")] {
            #expect(gate.dictationRefusal(into: field(role), context: context(bundleID)) == nil, "\(bundleID)")
        }
        #expect(gate.dictationRefusal(into: field("AXWebArea", ""), context: context("com.google.Chrome", host: "docs.google.com")) == nil)
    }
}
