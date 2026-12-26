// OnlySkyKit — what is said of the text the owner has selected (`TurnRun+SelectedText`).
import OnlySkyContract
import OnlySkyCore

extension Messages {
    static var selectionTooLong: String {
        tr("Il testo selezionato è troppo lungo: selezionane una parte.", "The selected text is too long: select a part of it.")
    }
    static var selectionChanged: String {
        tr("La selezione è cambiata: ecco il testo nuovo, non l'ho scritto.", "The selection has changed: here’s the new text, I haven’t typed it.")
    }
    static var selectionFailed: String {
        tr("Non sono riuscito a selezionare tutto il testo: non l'ho cambiato, ecco il nuovo.", "I couldn’t select all of the text: I left it as it was, and here’s the new one.")
    }
    static var notTypedHere: String {
        tr("Per sicurezza qui non lo scrivo io: se va bene, copialo da «Ultima risposta» nel menu.", "To be safe I’m not typing it here: if it’s fine, copy it from “Last reply” in the menu.")
    }
    static var leftSelected: String {
        tr("Il testo è ancora tutto selezionato: fai clic lì prima di scrivere, o lo cancelli.", "The text is still all selected: click there before you type, or you’ll erase it.")
    }
    static var selectToWrite: String {
        tr("Ecco il testo nuovo. Per metterlo al posto del tuo, seleziona il tuo e chiedimelo di nuovo.", "Here’s the new text. To put it in place of yours, select yours and ask me again.")
    }
    static var textHoldsObject: String {
        tr("Lì c'è un'immagine, un allegato o una menzione che andrebbe persa: ecco il testo nuovo, non l'ho scritto.", "There’s a picture, an attachment or a mention there that would be lost: here’s the new text, I haven’t typed it.")
    }
    static var textHasLayout: String {
        tr("Qui righe e rientri si rovinerebbero: ecco il testo nuovo, non l'ho scritto.", "Lines and indents would be spoiled here: here’s the new text, I haven’t typed it.")
    }
    static var newTextLosesSome: String {
        tr("Nel nuovo testo manca una parte del tuo (un link, un numero o quasi tutto): te lo mostro, senza scriverlo.",
           "The new text leaves out part of yours (a link, a number or nearly all of it): I’m showing it to you instead of typing it.")
    }
    static var typedInPart: String { tr("Il testo è cambiato solo in parte: «annulla» rimette il tuo.", "Only part of the text was changed: “undo” brings yours back.") }
    static var changedByApp: String {
        tr("L'app ha ritoccato quello che ho scritto: controlla, o di' «annulla».", "The app changed some of what I typed: check it, or say “undo”.")
    }
    /// `showsText`: the reply above is the text there was before.
    static func undoneInPart(showsText: Bool) -> String {
        let again = tr("Se non è tornato tutto, di' ancora «annulla».", "If it isn’t all back yet, say “undo” again.")
        return showsText ? again + tr(" Qui sopra c'è il testo di prima.", " The text from before is right above.") : again
    }
    static var nothingToChange: String { tr("Non c'è niente da cambiare.", "There’s nothing to change.") }
    /// While the voice speaks the microphone is off: a word is heard only between one passage and the next.
    static var readingAloud: String {
        tr("Leggo ad alta voce. Per fermarmi di' «basta» in una pausa, o premi il tasto per parlare.", "Reading aloud. To stop me say “stop” in a pause, or press the talk key.")
    }
    static var readingWithNoSound: String { tr("L'audio del Mac è spento: accendilo e ridimmelo.", "The Mac’s sound is off: turn it on and ask me again.") }

    static func counted(_ unit: SelectedTextOrder.Unit, _ count: Int) -> String {
        switch unit {
        case .words: count == 1 ? tr("Una parola.", "One word.") : tr("\(count) parole.", "\(count) words.")
        case .characters: count == 1 ? tr("Un carattere.", "One character.") : tr("\(count) caratteri, spazi compresi.", "\(count) characters, spaces included.")
        }
    }
}
