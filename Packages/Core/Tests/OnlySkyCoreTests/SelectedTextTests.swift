// What is asked of the text the owner has selected: the phrases, what the Mac does by itself, and the gate's rule for a text that takes its place.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

@Suite("Selected text — its phrases")
struct SelectedTextPhrasesTests {
    @Test("In both languages, as they are said", arguments: [
        ("Traduci questo in inglese.", .translate(into: "English")), ("traducilo in francese", .translate(into: "French")),
        ("OnlySky, traduci il testo selezionato in tedesco", .translate(into: "German")), ("Traducimelo in italiano", .translate(into: "Italian")),
        ("traduci in spagnolo quello che ho selezionato", .translate(into: "Spanish")), ("Translate this into Italian.", .translate(into: "Italian")),
        ("translate the selected text to French please", .translate(into: "French")),
        ("Rendilo più formale", .formal), ("riscrivi questa frase in modo più formale", .formal), ("rendi questo testo un po' più professionale", .formal),
        ("make it more formal", .formal), ("Rewrite this in a more formal tone.", .formal), ("rendilo meno formale", .informal), ("make this sound friendlier", .informal),
        ("Accorcialo.", .shorten), ("accorcia questo testo", .shorten), ("fallo più corto", .shorten), ("shorten it", .shorten), ("make it a bit shorter", .shorten),
        ("semplificalo", .simplify), ("rendilo più chiaro", .simplify), ("make this simpler", .simplify),
        ("Correggi gli errori", .correct), ("correggi gli errori di battitura in questa frase", .correct), ("correggilo", .correct), ("sistema la punteggiatura", .correct),
        ("Fix the typos", .correct), ("correct the mistakes in this", .correct), ("proofread this", .correct),
        ("Riassumilo", .summarize), ("riassumi quello che ho selezionato", .summarize), ("fammi un riassunto di questo testo", .summarize),
        ("summarize this for me", .summarize), ("sum it up", .summarize),
        ("Leggimelo ad alta voce", .readAloud), ("leggimelo", .readAloud), ("leggi questo testo a voce alta", .readAloud), ("read it out loud", .readAloud),
        ("read this to me", .readAloud), ("quante parole sono?", .count(.words)), ("Quante parole ci sono in questo testo?", .count(.words)),
        ("how many words are there", .count(.words)), ("how many words does this have?", .count(.words)), ("quanti caratteri ha questo testo", .count(.characters)),
        ("Tutto maiuscolo", .letterCase(.upper)), ("mettilo tutto in minuscolo", .letterCase(.lower)), ("con le iniziali maiuscole", .letterCase(.initials)),
        ("make it all caps", .letterCase(.upper)), ("convert to lowercase", .letterCase(.lower)), ("title case", .letterCase(.initials)),
    ] as [(String, SelectedTextOrder)])
    func orders(sentence: String, order: SelectedTextOrder) {
        #expect(SelectedTextPhrases.order(in: sentence) == order, "\(sentence)")
    }

    @Test("A word for another, as it was said", arguments: [
        ("Sostituisci casa con cosa.", "casa", "cosa"), ("OnlySky, sostituisci la parola perché con poiché", "perché", "poiché"),
        ("Replace Monday with Tuesday, please.", "Monday", "Tuesday"), ("rimpiazza «buon giorno» con «buongiorno»", "buon giorno", "buongiorno"),
        ("sostituisci Mario Rossi con Luca Bianchi", "Mario Rossi", "Luca Bianchi"), ("Sostituisci casa con la casa nuova", "casa", "la casa nuova"),
        ("Rimpiazza la parola casa con cosa in questo testo", "casa", "cosa"), ("replace Marco with Luca in this text, please", "Marco", "Luca"),
        ("sostituisci \"a domani\" con \"a domani, e porta il vino nel cestino\"", "a domani", "a domani, e porta il vino nel cestino"),
        ("sostituisci un poco con un po'", "un poco", "un po'"), ("sostituisci prima con dopo", "prima", "dopo"), ("sostituisci e con o", "e", "o"),
        ("sostituisci € con euro", "€", "euro"), ("sostituisci 3,5 con 4,5", "3,5", "4,5"),
    ])
    func replaces(sentence: String, old: String, new: String) {
        #expect(SelectedTextPhrases.order(in: sentence) == .replace(old, with: new), "\(sentence)")
    }

    @Test("A place, a second order, which one of them: more than the two words, and the planner's", arguments: [
        "Sostituisci Marco con Luca nel titolo", "Sostituisci lunedì con martedì in tutto il documento", "Sostituisci lunedì con martedì dappertutto",
        "Sostituisci Marco con Luca e manda la mail", "Sostituisci Marco con Luca, poi salva", "Sostituisci Marco con Luca. Poi salva", "sostituisci Marco con Luca due volte",
        "Replace Monday with Tuesday everywhere", "Replace Marco with Luca and send it", "replace Marco with Luca in the title", "Sostituisci il primo Marco con Luca",
        "sostituisci l'ultimo Marco con Luca", "replace the second Marco with Luca", "sostituisci caffè con latte con tè", "sostituisci Marco con «Luca» nel titolo",
        "sostituisci Marco con Luca che è il nome giusto", "sostituisci la data con quella della riunione di domani",
    ])
    func replacesMore(sentence: String) {
        #expect(SelectedTextPhrases.order(in: sentence) == nil, "\(sentence)")
    }

    @Test("The open microphone drops none of them", arguments: ["leggimelo", "tutto maiuscolo", "accorcialo", "make it more formal", "all caps"])
    func openMic(sentence: String) {
        #expect([.command, .likelyCommand].contains(OpenMicFilter().judge(sentence, context: OpenMicContext())), "\(sentence)")
    }

    @Test("What is on the screen, and what says more, is not about the selection", arguments: [
        "Traduci la pagina in inglese", "traduci questa mail in inglese e mandala a Marco", "come si traduce casa in inglese?", "riassumi la pagina", "riassumi questo video",
        "leggimi l'ultima mail", "leggi il messaggio di Marco", "correggi", "accorcia il video", "togli la punteggiatura", "cambia il colore con il blu", "translate the page to French",
        "read my email", "scrivi tutto maiuscolo ciao", "rendi la finestra più grande", "make the window smaller", "quante parole sai?", "fallo",
    ])
    func others(sentence: String) {
        #expect(SelectedTextPhrases.order(in: sentence) == nil, "\(sentence)")
    }
}

@Suite("Selected text — done by the Mac")
struct SelectedTextWorkTests {
    @Test("Whole words only, and a capital stays one")
    func replacing() {
        #expect(SelectedTextWork.replacing("casa", with: "cosa", in: "Casa mia, la casa e il casale: CASA.") == "Cosa mia, la cosa e il casale: COSA.")
        #expect(SelectedTextWork.replacing("5", with: "6", in: "5 kg, 1,5 kg, 5.") == "6 kg, 1,5 kg, 6.")
        // A link leads where it led.
        #expect(SelectedTextWork.replacing("casa", with: "cosa", in: "La casa: www.casa.example, info@casa.example") == "La cosa: www.casa.example, info@casa.example")
        #expect(SelectedTextWork.replacing("casa", with: "cosa", in: "https://casa.example") == nil)
        #expect(SelectedTextWork.replacing("perché", with: "poiché", in: "Perché no?") == "Poiché no?")
        #expect(SelectedTextWork.replacing("a.b", with: "$1", in: "a.b axb") == "$1 axb")
        #expect(SelectedTextWork.replacing("monday", with: "Tuesday", in: "On Monday") == "On Tuesday")
        #expect(SelectedTextWork.replacing("casa", with: "cosa", in: "casale") == nil)
    }

    @Test("Capitals and counting")
    func lettersAndCounts() {
        #expect(SelectedTextWork.letters(.upper, "perché no") == "PERCHÉ NO" && SelectedTextWork.letters(.initials, "mario rossi") == "Mario Rossi")
        // What had capitals of its own keeps them.
        #expect(SelectedTextWork.letters(.initials, "la NASA e l'iPhone: perché no") == "La NASA E L'iPhone: Perché No")
        #expect(SelectedTextWork.letters(.initials, "TUTTO MAIUSCOLO") == "Tutto Maiuscolo")
        #expect(SelectedTextWork.letters(.upper, "vedi https://a.example/bC ora") == "VEDI https://a.example/bC ORA")
        #expect(SelectedTextWork.count(.words, in: "Ciao, come stai?\nBene — l'ho visto.") == 6 && SelectedTextWork.count(.characters, in: "è qui 👍🏽") == 7)
    }

    @Test("What a model wrote takes the shape of the text it replaces")
    func fitted() {
        #expect(SelectedTextWork.fitted("Hello Marco\n", to: " Ciao Marco ") == " Hello Marco ")
        #expect(SelectedTextWork.fitted("Hello\n\nMarco", to: "Ciao Marco") == "Hello Marco")
        #expect(SelectedTextWork.fitted("Hello\nMarco\u{1b}[A", to: "Ciao\nMarco\n") == "Hello\nMarco[A\n")
        #expect(SelectedTextWork.fitted("a\tb", to: "x y") == "a b" && SelectedTextWork.fitted("a\tb\r\nc", to: "x\ty\nz") == "a\tb\nc")
        #expect(SelectedTextWork.fitted(" \n", to: "Ciao") == "")
    }

    @Test("The line ends of other systems are line breaks like any other, wherever they stand", arguments: ["\r\n", "\r"])
    func otherLineEnds(end: String) {
        #expect(SelectedTextWork.fitted("CIAO ANNA" + end, to: "ciao anna" + end) == "CIAO ANNA\n")
        #expect(SelectedTextWork.fitted("CIAO" + end + "ANNA", to: end + "ciao" + end + "anna" + end + end) == "\nCIAO\nANNA\n\n")
    }

    @Test("A number written in groups is lost when a digit of it changes, or when it is not there", arguments: [
        ("Per la casa chiama il 333 123 4567 domani.", "Per la casa chiama il 333 123 4576."), ("Per la casa chiama il 333 123 4567 domani.", "Chiama domani per la casa."),
        ("Chiama lo 02/1234567.", "Chiama lo 02/1234576."), ("Chiama il +39 333.123.4567.", "Chiama il 333.123.4567."), ("Call 555-123-4567 now.", "Call 555-4567 now."), ("Il 333 123 4567 è mio.", "Il 123 333 4567 è mio."),
        ("La tessera è 4512-8890-1123, la porti tu?", "La tessera è 4512-8890-1132, la porti?"), ("Per la casa chiama il 3331234567.", "Per la casa chiama il 333 123 4576."), ("Chiama il 333\u{A0}123\u{A0}4567.", "Chiama il 333 123 4568."),
        ("Bonifico a IT60 X054 2811 1010 0000 0123 456 entro venerdì.", "Bonifico a IT60 X054 2811 1010 0000 0132 456."), ("Bonifico a IT60 X054 2811 1010 0000 0123 456 entro venerdì.", "Bonifico entro venerdì."),
        ("Bonifico a IT60 X054 2811 1010 0000 0123 456.", "Bonifico a IT06 X054 2811 1010 0000 0123 456."), ("Paga su GB29 NWBK 6016 1331 9268 19.", "Paga su GB29 NBWK 6016 1331 9268 19."), ("Paga su IT60X0542811101000000123456.", "Paga su IT60Y0542811101000000123456."),
    ])
    func losesNumber(original: String, text: String) {
        #expect(SelectedTextWork.losesSome(text, of: original))
    }

    @Test("So are a code, a short number, an address, and a date or an hour that is another", arguments: [
        ("Il sort code è 12-34-56, il conto 12345678.", "Sort code 12-34-65, conto 12345678."), ("Il sort code è 12-34-56, scrivimi.", "Scrivimi."), ("Il sort code è 12-03-56.", "Sort code 12-03-65."), ("Chiama lo 02.33.4455 domani.", "Chiama lo 02.33.4545 domani."),
        ("Chiama lo 06-12-3456 domani, ciao.", "Chiama domani."), ("Chiama lo 02.33 4455.", "Chiama il 4455."), ("Pagami 1,250,000 euro.", "Pagami 1,520,000 euro."), ("Il totale è 12.500 euro.", "Totale 15.200 euro."), ("Costa 12,50 euro.", "Costa 15,20 euro."), ("Costa 12.50 €.", "Costa 15.20 €."),
        ("Il codice è 48213, usalo.", "Usa il codice 48231."), ("Il PIN è 4821.", "PIN 482."), ("Chiama lo 02.33.44.00.", "Chiama lo 02.33.44."), ("Costa 2.000,00 euro.", "Costa 3.000 euro."), ("Targa 1234BCD.", "Targa 1234BDC."), ("Vedi stai.io.", "Vedi il sito."), ("Il codice è 482 137.", "Usa 482 173."), ("Nato nel 1985.", "Nato nel 1958."),
        ("Codice fiscale RSSMRA80A01H501U, grazie.", "CF RSSMRA80A01H501V."), ("Il volo AZ1234 parte alle 7:45.", "Il volo AZ1243 parte alle 7:45."), ("Il volo AZ1234 parte alle 7:45.", "Il volo parte alle 7:45."), ("Il volo AZ1234.", "Il volo AZ12345."), ("Il volo AZ1234.", "Il volo KZ1234."),
        ("Targa AB123CD, colore blu.", "Targa AB132CD, blu."), ("Targa AB 123 CD, blu.", "Targa AB 132 CD, blu."), ("Targa AB-123-CD, blu.", "Targa BA-123-CD, blu."), ("La password è Tr0ub4dor&3, non dirla.", "Password: Troubador&3."), ("La password è Gatto2024.", "Password: gatto2024."),
        ("Vedi example.com/listino per i prezzi.", "Vedi il sito per i prezzi."), ("Vedi example.com/listino.", "Vedi example.com/listini."), ("Vedi example.com/listino.", "Vedi example.com/listino2."), ("Vedi example.com.", "Vedi il sito."), ("Vedi https://example.com/a?id=123.", "Vedi https://example.com/a?id=132."),
        ("Vedi https://example.com/a per favore.", "Vedi https://example.com/a/b."), ("Scrivi a marco.rossi@example.com.", "Scrivi a marco.rosso@example.com."), ("Ci vediamo il 12/03/2027 alle 10.30.", "Ci vediamo il 13/02/2027 alle 10.30."), ("Ci vediamo il 12/03/2027 alle 10.30.", "Ci vediamo il 12/03/2027 alle 11.30."),
    ])
    func losesCode(original: String, text: String) {
        #expect(SelectedTextWork.losesSome(text, of: original))
    }

    @Test("It is not when it is only written otherwise; and dates, hours and ranges are words like any other", arguments: [
        ("Chiama il 333 123 4567 domani.", "Domani chiama il 333-123-4567."), ("Chiama il 3331234567.", "Chiama il 333 123 4567."), ("Chiama il 333 123 4567.", "Call (333) 123 4567."), ("Chiama il 333 123 4567 domani.", "Chiama 2 volte il 333 123 4567."),
        ("Bonifico a IT60 X054 2811 1010 0000 0123 456 entro venerdì.", "Bonifico a IT60X0542811101000000123456."), ("Bonifico a IT60X0542811101000000123456.", "Bonifico a IT60 X054 2811 1010 0000 0123 456."),
        ("Il totale è 1.250.000 euro.", "The total is 1,250,000 euros."), ("Da 10.000-15.000 euro.", "Tra 10.000 e 15.000 euro."), ("Pagine 120-135.", "Da pagina 120 a 135."), ("Anno 2024/2025.", "Tra il 2024 e il 2025."),
        ("Ci vediamo il 25/05/2026 alle 10.30.", "See you on May 25, 2026 at 10:30."), ("Entro il 2026-05-25 18.00.", "By 25 May, 6 pm."), ("Aperto 9.30-12.30 e 14.00-18.00.", "Open 9:30 am to 12:30 pm and 2 to 6 pm."), ("Siamo in 3 o 4.", "Siamo pochi."),
        ("Siamo 3 persone, 120 al massimo.", "Siamo tre persone, centoventi al massimo."), ("Il totale è 1.250,50 euro.", "The total is 1,250.50 euros."), ("Costa 12,50 €.", "It costs €12.50."), ("Il codice è 48213.", "The code is 48 213."), ("Circa 20-30 persone.", "Tra 20 e 30 persone."),
        ("Ci vediamo il 25/05.", "See you on May 25."), ("Ci vediamo il 25/05/2026.", "Ci vediamo il 25 maggio 2026."), ("Ci vediamo il 25/05/26.", "See you on 05/25/2026."), ("Il 25 maggio 2026 alle 14.30.", "On May 25 at 2:30 pm."), ("On May 21st, 2026 at 10am.", "Il 21 maggio alle dieci."),
        ("scrivi a marco.rossi@example.com,grazie", "Scrivi a marco.rossi@example.com, grazie."), ("Tel.3331234567, 1.500,00 € al mese.", "Telefono 333 123 4567, €1,500.00 a month."), ("Valutazione 4/5, aperti 24/7.", "Rated 4 out of 5, always open."),
        ("Nel 2026 ci vediamo.", "See you in 2026."), ("Il volo AZ1234 parte alle 7:45.", "Flight AZ 1234 leaves at 7.45 am."), ("Targa AB 123 CD, blu.", "Blu, targata AB123CD."), ("l'iban è de89370400440532013000", "L'IBAN è DE89 3704 0044 0532 0130 00."), ("La password è Tr0ub4dor&3, non dirla.", "Password: «Tr0ub4dor&3»."),
        ("Vedi https://example.com/listino, ciao.", "Guarda (example.com/listino)."), ("Vedi example.com/listino.", "Vedi https://example.com/listino"), ("piove.vieni dopo? fa freddo.grazie", "Piove. Vieni dopo? Fa freddo, grazie."), ("A 10-minute walk, 5-star hotel.", "Dieci minuti a piedi, hotel a cinque stelle."),
        ("non lo so.me lo dici tu", "Non lo so. Me lo dici tu."), ("arrivo.in ritardo", "Arrivo in ritardo."), ("Arrivo in 20min.", "Arrivo in 20 minuti."), ("Sono 10mila euro.", "It is 10,000 euros."), ("Ha 90enne la nonna.", "La nonna ha novant'anni."),
        ("Costa 15,00 euro.", "Costa 15 euro."), ("Costa 2.000,00 euro.", "Costa 2.000 euro."), ("It costs $1,200.00.", "Costa 1.200 dollari."),
    ])
    func keepsNumber(original: String, text: String) {
        #expect(!SelectedTextWork.losesSome(text, of: original))
    }
}

@Suite("Selected text — the gate")
struct OwnTextGateTests {
    private static let field = UIElement(id: 1, role: "AXTextArea", label: "Corpo", value: "Ciao", frame: .zero, enabled: true, focused: true, secure: false)

    private func decision(_ original: String, _ text: String, in bundleID: String = "com.apple.TextEdit", app: String = "TextEdit") async -> GateDecision? {
        await SafetyGate(policy: SafetyPolicy()).decideReplacement(
            of: original, with: text, target: Self.field, context: GateContext(utterance: "accorcialo", appName: app, bundleID: bundleID)
        )
    }

    @Test("In a field nobody is asked, with an address that was there already")
    func allowed() async {
        #expect(await decision("Ciao a tutti quanti, come state?", "Ciao, come state?")?.verdict == .allow)
        #expect(await decision("ok", "all right then")?.verdict == .allow)
        #expect(await decision("Scrivimi su www.esempio.it/orari per gli orari", "Orari: www.esempio.it/orari", in: "net.whatsapp.WhatsApp", app: "WhatsApp")?.verdict == .allow)
    }

    @Test("More than three times as long, or where text is run: judged like any other")
    func usualRules() async {
        #expect(await decision("Ciao a tutti", String(repeating: "parola ", count: 12)) == nil)
        #expect(await decision("ls", "rm -rf", in: "com.apple.Terminal", app: "Terminale") == nil)
        #expect(await decision("ciao", "hello", in: "com.apple.Spotlight", app: "Spotlight") == nil)
    }

    @Test("On a page nobody listed, all of the field only when it is one line with nothing but text in it", arguments: [
        ("wiki.azienda.example", ""), ("confluence.azienda.example", "Area di modifica principale"), ("www.blog.example", "Blocco: Paragrafo"), ("jira.azienda.example", "Descrizione"),
        ("posta.azienda.example", "Corpo del messaggio"), ("moodle.scuola.example", "Risposta"), ("notes.example", ""),
    ])
    func unknownPage(host: String, label: String) {
        let field = Self.area(label)
        let gate = SafetyGate(policy: SafetyPolicy()), context = GateContext(utterance: "accorcialo", appName: "Safari", bundleID: "com.apple.Safari", pageHost: host)
        #expect(gate.isPlainField(field, holding: "Ciao Marco, a domani.\n", context: context))
        #expect(!gate.isPlainField(field, holding: "Ciao Marco,\na domani.", context: context) && !gate.isPlainField(field, holding: "Ciao\r\nMarco", context: context))
        #expect(!gate.isPlainField(field, holding: "Ciao Marco, a domani.", andElements: true, context: context))
    }

    @Test("In a chat, in the browser or not, several lines too", arguments: [("Safari", "com.apple.Safari", "web.whatsapp.com"), ("Safari", "com.apple.Safari", "teams.microsoft.com"), ("Messaggi", "com.apple.MobileSMS", nil)] as [(String, String, String?)])
    func chat(app: String, bundleID: String, host: String?) {
        let context = GateContext(utterance: "accorcialo", appName: app, bundleID: bundleID, pageHost: host)
        #expect(SafetyGate(policy: SafetyPolicy()).isPlainField(Self.area("Scrivi un messaggio"), holding: "Ciao Marco,\na domani.", context: context))
        for role in ["AXTextArea", "AXTextField"] {
            #expect(!SafetyGate(policy: SafetyPolicy()).isPlainField(Self.area("Scrivi un messaggio", role), holding: "Ciao Marco, a domani.", andElements: true, context: context))
        }
    }

    private static func area(_ label: String, _ role: String = "AXTextArea") -> UIElement {
        UIElement(id: 1, role: role, label: label, value: nil, frame: .zero, enabled: true, focused: true, secure: false)
    }
}
