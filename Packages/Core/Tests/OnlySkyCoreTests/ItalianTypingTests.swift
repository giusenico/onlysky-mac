// «Scrivi…»: the very words are typed at once; what only tells about a text is left to a model.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let grammar = InstantGrammar()

@Suite("«Scrivi…»: the words, or about them")
struct ItalianTypingTests {
    @Test("The very words", arguments: [
        "ciao come stai", "ci vediamo alle nove", "arrivo fra dieci minuti", "torno fra poco", "ti chiamo dopo", "sono in ritardo di dieci minuti", "che bello", "che peccato", "che ne dici di domani", "che fai stasera?", "di niente", "in bocca al lupo", "su, dai",
        "la riunione è finita", "la password è segreta", "il numero di telefono è cambiato", "la lista non mi convince", "il titolo mi piace", "un attimo che arrivo", "un abbraccio", "due etti di prosciutto", "nel pomeriggio ci sono", "sul serio", "sulla strada di casa",
        "ti ho messo tutto quello che serve nella chat", "ho parlato in fretta", "meglio di no", "per domani va bene", "tutto bene", "quello rosso", "questa sera non posso", "le chiavi sono sul tavolo", "tu come stai", "la storia non finisce qui", "qui tutto bene", "qui il tempo è brutto", "il gatto dorme", "punto e basta", "ci vediamo sotto casa",
    ])
    func words(_ text: String) { #expect(grammar.match("Scrivi \(text)") == [.type(element: nil, text: text)]) }

    @Test("A sentence, whatever it opens with: it has a verb of its own", arguments: [
        "per me va bene", "per favore rispondimi presto", "per dire la verità non lo so", "sotto casa alle otto", "sopra il tavolo ci sono le chiavi", "in fondo hai ragione", "in alto i calici", "in grande stile", "qualcosa non va", "qualcosa di strano è successo",
        "meglio la prossima volta", "meglio il mare", "tu la conosci", "tu il pane l'hai preso", "lo stesso vale per me", "tu un giorno capirai", "la mail te la mando domani", "il codice te lo do dopo", "la password la so già", "il programma parte alle nove",
        "le note le porto io", "la data la decidiamo domani", "il numero l'ho perso", "il titolo piace a tutti", "la risposta l'ho già data", "la ricetta la trovi online", "un messaggio così non l'ho mai ricevuto", "gli auguri li faccio domani", "la canzone parla di te",
        "l'invito vale anche per voi", "la firma la metti tu", "la storia si ripete", "due punti di vista", "il biglietto costa dieci euro", "la presentazione inizia alle dieci", "il comando spetta a te",
        "questo messaggio si autodistruggerà", "le idee chiare", "quello che dici è vero", "quello che voglio è dormire", "tutto quello che hai fatto non basta", "questa mail è per te", "la lettera arriva domani", "tutto questo non ha senso",
        "la mail arriverà domani", "le risposte arrivano sempre tardi", "il messaggio ti arriva subito", "la relazione la consegno venerdì", "in fondo sei bravo", "per me no", "la parola spetta a voi", "la mail a Marco la mando domani", "la lettera al capo l'ho scritta ieri", "la mail di Marco è arrivata", "la data della riunione è cambiata", "le mail sono arrivate", "la password nuova non funziona", "la lista la fa Marco", "due messaggi non bastano", "la mail non è arrivata", "la risposta non te la do", "il codice non funziona",
    ])
    func sentences(_ text: String) { #expect(grammar.match("Scrivi \(text)") == [.type(element: nil, text: text)]) }

    @Test("Where something is, not where to write it", arguments: [
        "ho messo tutto nella chat", "ho scritto nella chat", "l'ho messo nel documento", "è tutto nel file", "trovi tutto nella mail", "guarda nella chat", "leggi nella mail", "è scritto nel messaggio", "giochiamo nel campo dietro casa", "ci vediamo al campo",
        "sono nella casella di posta", "ci sei nel gruppo", "siamo in rosso", "il conto è in rosso", "siamo in verde",
    ])
    func whereItIs(_ text: String) { #expect(grammar.match("Scrivi \(text)") == [.type(element: nil, text: text)]) }

    @Test("«Che…» exclaimed or asked, «di…» with a verb, goodbyes", arguments: [
        "che casino", "che coincidenza", "che disastro", "che stress", "che fatica", "che ansia", "che traffico", "che vergogna", "che storia", "che è successo", "che stai facendo", "che hai", "che mi racconti", "che voto hai preso", "che regalo", "che hai fatto ieri sera",
        "che lavoro fai", "che traffico c'è", "che ti serve", "che brutta storia", "di dove sei", "di chi è", "di che si tratta", "di più non posso", "di mattina non posso", "di certo non vengo", "a domani", "a più tardi", "alla prossima",
    ])
    func exclaimed(_ text: String) { #expect(grammar.match("Scrivi \(text)") == [.type(element: nil, text: text)]) }

    @Test("After a colon, whatever it is", arguments: [
        ("scrivi: la data di oggi", "la data di oggi"), ("Scrivi: a domani", "a domani"), ("scrivi qui: ciao a tutti", "ciao a tutti"), ("digita: un messaggio", "un messaggio"),
    ])
    func afterColon(_ said: String, _ text: String) { #expect(grammar.match(said) == [.type(element: nil, text: text)]) }

    @Test("About a text, where it goes, or how", arguments: [
        "la data di oggi", "un riassunto di questa pagina", "un breve riassunto", "un riassunto di quello che è successo", "la lista della spesa", "il mio indirizzo", "la mia email", "la password", "due righe per ringraziare Marco", "una poesia sul mare",
        "l'oggetto riunione di domani", "l'ora", "gli auguri a Laura", "questa frase in inglese", "di nuovo l'oggetto", "di sì", "meglio questa frase", "che ci vediamo tra un'ora", "che arrivo alle nove", "che sono in ritardo", "appunti", "questo", "tutto quello che vedi",
        "qualcosa di carino", "per ringraziare Marco", "nel documento che la riunione è spostata", "nella mail che arrivo", "su Slack che arrivo", "scarpe rosse nella barra di ricerca", "Marco nel primo campo", "ciao nel campo Nome", "ciao nella chat", "buongiorno in francese",
        "ciao in maiuscolo", "il titolo in grassetto", "più grande", "tu una risposta", "a Luca che arrivo",
        "un'email a Marco", "una mail al capo", "la mia data di nascita", "tre frasi sul mare", "un post su Roma", "un testo sul mare", "il messaggio per Marco", "la mia firma", "il mio nome", "il mio telefono", "una risposta gentile", "qualche riga su di me", "due parole di benvenuto",
        "quello che ho detto prima", "quello che vedi e leggi", "quello che è scritto qui", "la stessa frase di prima", "a mano", "a Marco", "al capo che arrivo", "ad Anna di venire", "meglio", "tutto in maiuscolo", "tutto in inglese",
        "che arrivo", "che arrivo tardi", "che vengo", "che ho fame", "che ti amo", "che hai ragione", "che Marco arriva domani", "che stasera non vengo", "che la riunione è alle nove", "che va tutto bene", "che piove", "che sei bravo", "che lavoro fino a tardi", "che domani hai la visita",
        "un messaggio non troppo lungo", "una risposta non formale", "la risposta non troppo secca", "la prima parola che mi viene in mente", "un promemoria domani ho il dentista", "il messaggio ci vediamo domani", "il titolo arrivo tardi", "la data, l'ora e il luogo", "un messaggio a Marco arrivo tardi", "la risposta che ti ho dato", "la mail di ieri",
        "per me una mail a Laura", "per me a Marco che arrivo", "per favore una mail a Marco", "per favore ciao come stai", "per favore che arrivo tardi", "per dirgli che non vengo", "tu un messaggio che mi piace", "qualcosa che faccia ridere", "lo stesso messaggio di ieri",
        "arrivo subito nella chat", "ti voglio bene nella chat", "cerca nella barra di ricerca", "sotto il titolo la data", "in fondo alla pagina che ho finito", "in cima buongiorno a tutti", "di venire alle nove", "di nuovo ciao",
        "qui il titolo", "sotto cordiali saluti", "in fondo grazie a tutti", "grazie a tutti in fondo", "virgola", "punto interrogativo",
    ])
    func about(_ text: String) { #expect(grammar.match("Scrivi \(text)") == nil) }

    @Test("What to write in it comes after the name of the text: another subject, an order, a person", arguments: [
        "il messaggio a Marta la cena inizia alle otto", "la mail a Marco la consegna slitta a lunedì", "il titolo la prova del nove", "il messaggio a Marta la cena è alle otto", "la mail al capo la riunione va spostata", "la risposta a Laura non vengo",
        "il messaggio di auguri a Marta la festa comincia alle nove", "il messaggio a Marta è tardi", "la mail a Marco la chiamo domani", "il messaggio la cena inizia alle otto", "la mail la consegna slitta", "il messaggio lo studio chiude alle otto",
        "il messaggio la chiamo domani", "il messaggio sono in ritardo", "il messaggio mi sono perso", "il messaggio ci sono problemi", "il messaggio c'è traffico", "il messaggio arrivano alle otto", "il messaggio non vengo", "il messaggio Marta arriva domani", "la nota domani arriva il tecnico",
        "il promemoria chiama il dentista", "la nota compra il latte", "una nota chiama il dentista", "un promemoria arriva il tecnico", "un messaggio sono in ritardo", "il messaggio lascia le chiavi sotto lo zerbino", "la nota manca il latte", "la nota inizia la dieta", "in fondo la cena inizia alle otto",
    ])
    func itsContent(_ text: String) { #expect(grammar.match("Scrivi \(text)") == nil) }

    @Test("In English too", arguments: [
        "a comma", "a question mark", "hello at the bottom", "best regards at the end", "something nice", "something I like", "everything I wrote", "the text I copied", "what I say", "my password", "my email address", "hello in the chat", "the title in red", "it in the document", "a message to Mark", "of the document",
        "the message to Marta dinner starts at eight", "the email to Mark the delivery is late", "the reminder call the dentist", "the note Marta is late",
    ])
    func english(_ text: String) { #expect(grammar.match("Type \(text)") == nil) }

    @Test("Typed in English as they are", arguments: [
        "of course", "to be honest I don't know", "back in five minutes", "up to you", "about time", "me too", "my bad", "something came up", "something is wrong", "everything is fine", "are you there", "is it ready", "my phone died", "the food is ready", "the same to you", "better late than never",
        "the text is too long", "it's all in the document", "I put it in the chat", "see you in the chat", "we are in red", "we are late", "it is fine", "the email is late", "this message is for you",
    ])
    func typedInEnglish(_ text: String) { #expect(grammar.match("Type \(text)") == [.type(element: nil, text: text)]) }

    @Test("Written in English as they are", arguments: ["the meeting is at nine", "my flight is late", "she is on her way", "something came up", "can you call me back", "what time is it", "where are you", "everything is fine", "of course", "that's fine", "what are you doing", "when is the deadline"])
    func writtenInEnglish(_ text: String) { #expect(grammar.match("Write \(text)") == [.type(element: nil, text: text)]) }

    @Test("Still to compose", arguments: ["that I'm late", "to Mark that I'm late", "the report", "the email that is due", "a summary", "my report about the sea", "what the meeting is about", "unit tests", "thank you to Anna", "something nice", "the list of things I have to do", "he said that", "what is on the screen", "what was said in the meeting", "what is the capital of France", "my last will and testament", "the company needs", "the message to Marta dinner starts at eight", "the note dinner starts at eight", "the reminder call the dentist"])
    func composedInEnglish(_ text: String) { #expect(grammar.match("Write \(text)") == nil) }
}
