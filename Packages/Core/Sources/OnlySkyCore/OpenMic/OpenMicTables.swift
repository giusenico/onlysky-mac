// OnlySkyCore — phrase tables of the open microphone filter (Italian and English). Every entry is in
// `TextNormalizer.normalize` form: lowercase, no accents, punctuation and apostrophes as word breaks.
enum OpenMicTables {
    // MARK: Request verbs

    /// Computer-task verbs: imperative (tu) and infinitive. Clitic forms are derived ("aprilo", "mostrami",
    /// "aprirlo"); after "mi" the present "-are" form counts too ("mi cerchi il numero?").
    static let italianVerbs: [(imperative: String, infinitive: String)] = [
        ("apri", "aprire"), ("chiudi", "chiudere"), ("cerca", "cercare"), ("trova", "trovare"), ("scrivi", "scrivere"),
        ("digita", "digitare"), ("clicca", "cliccare"), ("premi", "premere"), ("tocca", "toccare"),
        ("seleziona", "selezionare"), ("copia", "copiare"), ("incolla", "incollare"), ("taglia", "tagliare"),
        ("vai", "andare"), ("torna", "tornare"), ("scorri", "scorrere"), ("mostra", "mostrare"), ("leggi", "leggere"),
        ("rispondi", "rispondere"), ("invia", "inviare"), ("manda", "mandare"), ("spedisci", "spedire"),
        ("inoltra", "inoltrare"), ("salva", "salvare"), ("scarica", "scaricare"), ("carica", "caricare"),
        ("crea", "creare"), ("cancella", "cancellare"), ("elimina", "eliminare"), ("rimuovi", "rimuovere"),
        ("sposta", "spostare"), ("rinomina", "rinominare"), ("continua", "continuare"), ("prosegui", "proseguire"),
        ("riprova", "riprovare"), ("ripeti", "ripetere"), ("metti", "mettere"), ("avvia", "avviare"),
        ("lancia", "lanciare"), ("ferma", "fermare"), ("riassumi", "riassumere"), ("spiega", "spiegare"),
        ("traduci", "tradurre"), ("controlla", "controllare"), ("verifica", "verificare"), ("compila", "compilare"),
        ("aggiungi", "aggiungere"), ("togli", "togliere"), ("ingrandisci", "ingrandire"), ("riduci", "ridurre"),
        ("rimpicciolisci", "rimpicciolire"), ("minimizza", "minimizzare"), ("massimizza", "massimizzare"),
        ("annulla", "annullare"), ("ricarica", "ricaricare"), ("aggiorna", "aggiornare"), ("stampa", "stampare"),
        ("condividi", "condividere"), ("ordina", "ordinare"), ("descrivi", "descrivere"), ("elenca", "elencare"),
        ("riproduci", "riprodurre"), ("alza", "alzare"), ("abbassa", "abbassare"), ("imposta", "impostare"),
        ("attiva", "attivare"), ("disattiva", "disattivare"), ("evidenzia", "evidenziare"), ("inserisci", "inserire"),
        ("scegli", "scegliere"), ("modifica", "modificare"), ("cambia", "cambiare"), ("suona", "suonare"),
        ("scrolla", "scrollare"),
    ]
    /// Irregular forms: "di'" (dire) only with a clitic, since bare "di" is a preposition; "vacci".
    static let extraItalianForms: Set<String> = [
        "dimmi", "dicci", "dillo", "digli", "dille", "dimmelo", "diglielo", "diccelo", "dire", "dirmi", "dirci", "dirgli",
        "dirle", "dirlo", "vacci",
    ]
    static let clitics: [String] = [
        "mi", "ti", "ci", "vi", "lo", "la", "li", "le", "gli", "ne", "melo", "mela", "meli", "mele", "mene", "telo", "tela",
        "celo", "cela", "glielo", "gliela", "glieli", "gliele", "gliene",
    ]
    static let englishVerbs: [String] = [
        "open", "close", "search", "find", "write", "type", "click", "press", "hit", "tap", "select", "copy", "paste", "cut",
        "go", "scroll", "show", "read", "tell", "reply", "respond", "answer", "send", "forward", "save", "download", "upload",
        "create", "make", "delete", "remove", "cancel", "move", "rename", "continue", "retry", "put", "start", "launch", "stop",
        "summarize", "summarise", "explain", "translate", "check", "add", "zoom", "minimize", "minimise", "maximize",
        "maximise", "undo", "redo", "play", "pause", "mute", "unmute", "switch", "describe", "print", "refresh", "reload",
        "submit", "compose", "draft", "list", "sort", "enter", "highlight", "share", "edit", "insert", "choose", "pick",
    ]
    /// Requests that start with more than one word ("fammi vedere", "take a screenshot").
    static let verbPhrases: [[String]] = [
        "fammi vedere", "fai clic", "fai doppio clic", "fai uno screenshot", "fai scorrere", "fai partire", "fallo partire", "falla partire", "falli partire", "falle partire", "doppio clic",
        "clic su", "try again", "look up", "look for", "take a screenshot", "fill in", "fill out", "turn on", "turn off",
        "turn up", "turn down", "double click", "right click",
    ].map(words)

    /// Every single-word form that starts a request.
    static let verbForms: Set<String> = {
        var forms = extraItalianForms.union(englishVerbs)
        for (imperative, infinitive) in italianVerbs {
            forms.insert(imperative)
            forms.insert(infinitive)
            let infinitiveStem = String(infinitive.dropLast())
            for clitic in clitics {
                forms.insert(imperative + clitic)
                forms.insert(infinitiveStem + clitic)
            }
        }
        return forms
    }()

    /// Verb forms with an attached first-person pronoun ("mostrami", "aprimi", "dimmelo", "cercarmi"): addressed
    /// to whoever serves the speaker, so certain.
    static let firstPersonClitics: [String] = ["mi", "melo", "mela", "meli", "mele", "mene"]
    static let firstPersonForms: Set<String> = {
        var forms: Set<String> = ["dimmi", "dimmelo", "dicci", "diccelo", "dirmi", "dirmelo"]
        for (imperative, infinitive) in italianVerbs {
            for clitic in firstPersonClitics {
                forms.insert(imperative + clitic)
                forms.insert(String(infinitive.dropLast()) + clitic)
            }
        }
        return forms
    }()
    static let firstPersonPhrases: [[String]] = ["fammi vedere"].map(words)
    /// English: a listed verb followed by "me" ("show me", "tell me").
    static let englishFirstPerson = "me"

    /// Second person present of the "-are" verbs ("cerchi", "mostri", "copi"): a request only after "mi".
    static let secondPersonForms: Set<String> = Set(italianVerbs.compactMap { imperative, infinitive in
        guard infinitive.hasSuffix("are"), imperative.hasSuffix("a") else { return nil }
        let stem = String(imperative.dropLast())
        if stem.hasSuffix("i") { return stem }
        if stem.hasSuffix("c") || stem.hasSuffix("g") { return stem + "hi" }
        return stem + "i"
    })

    // MARK: Words before the request

    /// soft: dropped; modal and polite: a polite ask ("puoi", "per favore"); named: OnlySky addressed by name;
    /// greeting: "ciao"; clitic: "mi" ("mi apri…?").
    enum PrefixKind { case soft, modal, polite, named, greeting, clitic }

    /// Dropped from the start before looking for the verb, longest first.
    static let requestPrefixes: [(words: [String], kind: PrefixKind)] = {
        let soft = ["dai", "ok", "okay", "allora", "senti", "ascolta", "ora", "adesso", "now", "just", "grazie", "thanks",
                    "thank you", "scusa", "scusami", "no", "perfetto", "bene", "ecco", "quindi", "poi", "e", "and", "then",
                    "inizia a", "comincia a"]
        let modal = ["puoi", "potresti", "riesci a", "riusciresti a", "can you", "could you", "would you", "will you", "are you able to"]
        let polite = ["per favore", "per piacere", "please"]
        let named = OnlySkyName.spoken
        let greeting = ["ciao", "salve", "buongiorno", "buonasera", "buonanotte", "buon pomeriggio", "hey", "ehi", "hi", "hello",
                        "good morning", "good afternoon", "good evening", "good night"]
        let all = soft.map { (words($0), PrefixKind.soft) } + modal.map { (words($0), PrefixKind.modal) }
            + polite.map { (words($0), PrefixKind.polite) } + named.map { (words($0), PrefixKind.named) }
            + greeting.map { (words($0), PrefixKind.greeting) } + [(["mi"], PrefixKind.clitic)]
        return all.sorted { $0.0.count > $1.0.count }.map { (words: $0.0, kind: $0.1) }
    }()

    // MARK: Questions about the screen

    static let screenQuestionOpeners: [[String]] = [
        "cosa", "che cosa", "cos", "che c e", "c e", "che vedi", "quale", "quali", "dove", "quanti", "quante", "what", "which",
        "where", "how many", "is there", "are there",
    ].map(words)
    static let screenCues: Set<String> = [
        "vedi", "scritto", "schermo", "display", "pagina", "finestra", "scheda", "sito", "video", "immagine", "foto", "documento", "file",
        "mail", "email", "messaggio", "messaggi", "notifica", "notifiche", "link", "pulsante", "bottone", "pdf", "app",
        "desktop", "menu", "see", "written", "screen", "page", "window", "tab", "site", "website", "image", "picture", "photo",
        "document", "message", "messages", "notification", "notifications", "button",
    ]
    /// Second-person or screen-directed words: a screen question with one of these is certain ("cosa vedi?",
    /// "cosa c'è scritto?", "what's on screen?"); with only a screen noun it is likely ("dove sono i miei file?").
    static let directScreenCues: Set<String> = ["vedi", "see", "scritto", "written", "schermo", "screen", "display"]
    static let maxScreenQuestionWords = 15

    // MARK: Noise

    /// Interjections: an utterance made only of these (or of thanks) is noise.
    static let interjections: Set<String> = [
        "mm", "mmm", "mmmm", "mh", "mhm", "mmh", "hm", "hmm", "hmmm", "eh", "ehm", "ehh", "ehmm", "ah", "ahh", "ahah", "ahahah",
        "aha", "oh", "ohh", "uh", "uhm", "um", "umm", "uhh", "er", "erm", "boh", "beh", "bah", "mah", "uff", "uffa", "wow",
        "oops", "ops", "toh", "vabbe", "vabbuo", "cioe", "ecco", "insomma", "allora", "dai", "senti", "ehi", "hey", "eheh",
        "haha", "hahaha", "ahaha", "oddio", "huh", "ugh", "ouch", "whoa", "phew", "yay", "gosh", "geez", "jeez", "aww", "ooh", "oof", "dunno",
    ]
    static let thanks: Set<String> = ["grazie", "mille", "thanks"]
    /// What speech models write on silence, music or noise, as whole utterances.
    static let noisePhrases: Set<String> = [
        "thank you", "thank you very much", "thank you so much", "thanks a lot", "grazie a tutti", "grazie per l attenzione",
        "grazie per aver guardato", "grazie per aver seguito", "grazie e alla prossima", "alla prossima", "ciao a tutti e grazie",
        "you", "musica", "music", "applausi", "applause", "risate", "laughter", "silenzio", "silence", "rumore", "noise",
        "iscriviti", "please subscribe", "like and subscribe", "the end", "fine", "thank you all", "thanks all", "thank you everyone", "thanks everyone", "thanks everybody",
        "thank you for your attention", "thanks for your attention", "thank you for listening", "thanks for listening", "see you next time", "see you in the next video",
        "don t forget to subscribe",
    ]
    /// The same, recognised by their start ("Sottotitoli a cura di …").
    static let noisePrefixes: [[String]] = [
        "sottotitoli", "sottotitolato", "sottotitolo", "subtitles", "captions by", "amara org", "thanks for watching",
        "thank you for watching", "grazie per la visione", "iscriviti al canale", "trascrizione a cura di",
        "revisione a cura di", "transcribed by", "transcription by", "captioned by", "subscribe to the channel", "subscribe to my channel",
    ].map(words)
    /// Answers to a question OnlySky asked: commands while it waits for one, noise otherwise.
    static let answerWords: Set<String> = [
        "si", "no", "ok", "okay", "certo", "certamente", "esatto", "esattamente", "giusto", "perfetto", "bene", "va", "d",
        "accordo", "sicuro", "assolutamente", "forse", "niente", "nulla", "nessuno", "entrambi", "entrambe", "neanche",
        "nemmeno", "yes", "yeah", "yep", "yup", "nope", "sure", "alright", "all", "right", "correct", "exactly", "maybe",
        "none", "both", "nothing",
    ]

    // MARK: Conversation

    /// Single words that may be a request to OnlySky without a listed verb (when the instant grammar does not
    /// already take them): never ignored, always unsure.
    static let oneWordRequests: Set<String> = OpenMicEnglish.comparatives.union(EditPhrases.singleWords).union(SoundPhrases.singleWords).union(["autoscroll"]).union([
        "aiuto", "help", "avanti", "next", "aspetta", "wait", "indietro", "giu", "su", "up", "down", "again", "repeat", "screenshot", "riaggancia", "accedi",
    ])
    /// Phone talk and goodbyes at the start of an utterance: between people, ignored in every context.
    static let phoneOpeners: [[String]] = [
        "pronto", "ci sentiamo", "ci vediamo", "a dopo", "a domani", "a presto", "chi parla", "arrivederci", "see you",
        "talk to you", "bye", "goodbye", "who s calling", "who is calling", "see ya", "take care", "talk soon", "talk later", "speak soon", "speak to you", "catch you later",
        "have a nice", "have a good", "have a great", "have a lovely", "thanks for calling", "thank you for calling",
    ].map(words)
    /// Phone talk, and small talk when it is said to a person ("come stai, Marco?"): conversation, never a request.
    static let conversationOpeners: [[String]] = phoneOpeners
        + ["come stai", "come va", "tutto bene", "how are you", "nice to meet you"].map(words)
    /// Greetings that end a call or a meeting, as whole utterances.
    static let partingPhrases: Set<String> = [
        "ciao ciao", "ciao ciao ciao", "ok ciao", "okay ciao", "dai ciao", "allora ciao", "grazie ciao", "ciao grazie",
    ]
    /// First- and third-person statements ("ieri sono andato…", "secondo me…", "lui ha detto…").
    static let statementOpeners: [[String]] = [
        "io", "ieri", "l altro giorno", "stamattina", "stanotte", "secondo me", "penso che", "credo che", "mi sa che", "lui",
        "lei", "loro", "noi", "mio", "mia", "miei", "mie", "ho", "ha", "abbiamo", "hanno", "sono", "siamo", "era", "ero",
        "eravamo", "erano", "avevo", "aveva", "stavo", "stava", "c era", "mi sono", "mi ha", "mi hanno", "mi piace",
        "mi piacciono", "mi sembra", "ti ho", "gli ho", "le ho", "non so", "non lo so", "praticamente",
        "i", "im", "i m", "i ve", "we", "he", "she", "they", "my", "our", "yesterday", "last night", "it was", "there was",
        "in my opinion", "there were", "last week", "last month", "last year", "last time", "this morning", "this afternoon", "the other day", "the other night",
        "it seems", "it looks like", "basically", "got it",
    ].map(words)
    /// Words that show a request even without a listed verb: the utterance is then never called conversation.
    static let requestCues: [[String]] = [
        "ho bisogno", "avrei bisogno", "vorrei", "voglio", "mi serve", "mi servirebbe", "devi", "dovresti", "fammi", "fai",
        "aiutami", "i need", "i want", "i d like", "i would like", "you need to", "help me", "you should", "you have to", "you must",
    ].map(words)
    /// Tokens at the start where a request verb or cue keeps a long sentence from being called conversation.
    static let requestWindow = 6
    /// Longer than this with no request in the first `requestWindow` tokens: conversation.
    static let longSentenceWords = 40

    // MARK: Talk with OnlySky

    /// Small talk in the second person ("ciao, come stai?"), with or without "?".
    static let smallTalkOpeners: [[String]] = longestFirst([
        "come stai", "come va", "come ti senti", "come butta", "come te la passi", "che si dice", "mi senti",
        "piacere di conoscerti", "how are you", "how are you doing", "how are you feeling", "how is it going", "how s it going",
        "how s everything", "how do you do", "how have you been", "nice to meet you", "pleased to meet you", "how are things", "how s your day", "how is your day",
        "how you doing", "what about you", "how about you", "can you hear me", "do you hear me",
    ])
    /// Small talk only as a question: without "?" it answers one ("tutto bene, grazie").
    static let smallTalkQuestions: [[String]] = longestFirst([
        "tutto bene", "tutto ok", "tutto a posto", "ci sei", "is everything ok", "is everything okay", "is everything all right", "is everything alright",
        "everything ok", "everything okay", "everything all right", "everything alright", "everything good", "all good", "you ok", "you okay", "you all right", "you alright",
        "are you ok", "are you okay", "are you all right", "are you alright", "are you there", "you there",
    ])
    /// `statementOpeners` and remarks that it does not list: these are talk for `isTalk`, still doubtful for `judge`.
    static let remarkOpeners: [[String]] = statementOpeners + [
        "tutto bene", "tutto ok", "tutto a posto", "mi sento", "mi annoio", "mi manchi", "ti amo", "sto", "sei", "che bel",
        "che bella", "che bello", "che brutto", "che brutta", "che caldo", "che freddo", "che noia", "fa caldo", "fa freddo", "mi chiamo",
        "bravo", "brava", "non sono", "non mi", "non capisco", "i feel", "you re", "you are", "it s",
    ].map(words)
    /// Words before a statement ("oggi sono stanco").
    static let timeWords: Set<String> = [
        "oggi", "ieri", "domani", "stasera", "stamattina", "stanotte", "stavolta", "today", "tonight", "yesterday", "tomorrow",
    ]
    /// Words before a question or an ask that carry nothing ("ma perché…?"). Dropped only to recognise talk.
    static let talkLeadIns: Set<String> = ["ma", "pero", "beh", "boh", "mah", "oh", "ah", "eh", "uffa", "comunque", "but", "well", "so"]

    /// Asks for words, not for actions ("raccontami una barzelletta", "parliamo un po'").
    static let talkAsks: [[String]] = [
        "racconta una", "racconta un", "racconta qualcosa", "parliamo", "chiacchieriamo", "parla con me", "facciamo due chiacchiere",
        "facciamo quattro chiacchiere", "facciamo conversazione", "fammi ridere", "fammi compagnia", "tienimi compagnia",
        "fammi una domanda", "dammi un consiglio", "dammi un idea", "dammi qualche idea", "dimmi una barzelletta",
        "dimmi una curiosita", "dimmi un indovinello", "dimmi qualcosa", "possiamo parlare", "possiamo chiacchierare",
        "voglio parlare con te", "vorrei parlare con te", "ho voglia di parlare", "ho voglia di chiacchierare",
        "posso farti una domanda", "ti posso fare una domanda", "posso chiederti una cosa", "ti posso chiedere una cosa",
        "can we talk", "i want to talk to you", "can i ask you something", "let s talk", "let s chat", "let us talk", "talk to me",
        "talk with me", "chat with me", "make me laugh", "tell me a joke", "tell me a story", "tell me something", "tell me about",
        "teach me", "give me advice", "give me an idea", "recommend me", "sing me", "keep me company",
        "give me some advice", "give me a piece of advice", "give me some ideas", "let s have a chat", "can we chat", "could we talk", "can i ask you a question",
        "could i ask you a question", "may i ask you a question", "could i ask you something", "i d like to talk to you", "i feel like talking", "i feel like chatting", "cheer me up",
        "tell me a fun fact", "tell me a riddle",
    ].map(words)
    /// The same as verbs with "mi" attached ("parlami", "consigliarmi"), and in the present after "mi" ("mi racconti…?").
    private static let talkVerbs: [(imperative: String, infinitive: String, present: String)] = [
        ("racconta", "raccontar", "racconti"), ("parla", "parlar", "parli"), ("consiglia", "consigliar", "consigli"),
        ("suggerisci", "suggerir", "suggerisci"), ("insegna", "insegnar", "insegni"), ("canta", "cantar", "canti"),
        ("inventa", "inventar", "inventi"),
    ]
    static let talkAskForms: Set<String> = Set(talkVerbs.flatMap { [$0.imperative + "mi", $0.infinitive + "mi"] })
    static let talkPresentForms: Set<String> = Set(talkVerbs.map(\.present))
    /// "parliamo dopo", "possiamo parlare domani?": to a person, about another time.
    static let laterWords: Set<String> = ["dopo", "domani", "poi", "stasera", "piu", "later", "tomorrow", "tonight"]

    /// Questions about OnlySky itself: by their start, or with one of these verbs ("ma perché parli solo…?"). Followed by
    /// "a", "al"… the verb takes a recipient ("perché non rispondi a Marco?"): that may be a request.
    static let aboutOnlySkyQuestions: [[String]] = [
        "chi sei", "come ti chiami", "cosa sai fare", "che sai fare", "che cosa sai fare", "cosa puoi fare", "che puoi fare",
        "che cosa puoi fare", "quanti anni hai", "ti piace", "ti piacciono", "who are you", "what can you do", "what s your name",
        "what is your name", "how old are you", "do you like", "do you speak", "do you understand", "what else can you do", "what are you able to do", "who made you", "who created you",
    ].map(words)
    static let aboutOnlySkyVerbs: Set<String> = ["rispondi", "parli", "capisci", "ascolti", "scherzi"]
    static let recipientWords: Set<String> = ["a", "ad", "al", "allo", "alla", "ai", "agli", "alle", "to"]
    /// Words that point at the screen: an ask with one of these (or of `screenCues`) needs the Mac.
    static let nearDeictics: Set<String> = ["questo", "questa", "questi", "queste", "qui", "qua", "this", "these", "here"]

    // MARK: Approvals and acknowledgements

    /// Pure approvals and refusals, with no meaning of their own: an utterance made only of these (with
    /// `approvalExtras` and interjections or thanks around them) is `.ignore(.approvalLike)` in every context but
    /// `awaitingAnswer`. Nothing spoken approves a confirmation.
    static let pureApprovalPhrases: [String] = [
        "si", "no", "ok", "okay", "certo", "certamente", "esatto", "esattamente", "giusto", "perfetto", "bene", "va bene",
        "va benissimo", "d accordo", "sicuro", "assolutamente", "conferma", "confermo", "confermato", "confermalo", "approva",
        "approvo", "approvato", "autorizzo", "accetto", "vai", "vai pure", "procedi", "procedi pure", "fallo", "fallo pure",
        "fai pure", "non farlo", "non lo fare", "non procedere", "non ancora", "non ora", "yes", "yeah", "yep", "yup", "sure",
        "alright", "all right", "correct", "exactly", "right", "absolutely", "of course", "nope", "nah", "go ahead",
        "proceed", "do it", "confirm", "confirmed", "approve", "approved", "don t", "do not", "not now", "not yet",
        "sounds good", "go right ahead", "please do", "by all means", "i confirm", "i confirm it", "confirm it", "i approve", "i approve it", "approve it", "i accept",
        "i authorize", "i authorize it", "i authorise", "i authorise it", "authorized", "authorised", "that s fine", "that s ok", "that s okay", "that s right", "that s correct",
        "looks good", "works for me", "don t do it", "don t do that", "do not do it", "do not do that", "don t proceed", "do not proceed", "no way",
    ]
    /// Words that are also real commands: the resume family (OnlySky's own «di' continua per riprendere») and
    /// Undo or cancel. Approval-like only while a turn runs, when a confirmation can be pending; otherwise they are
    /// judged as commands ("annulla" is the grammar's Undo). While a task runs "annulla"/"cancel" also stop it
    /// through `InstantGrammar.isStop(_:whileRunning:)`, which the session checks before this filter.
    static let commandApprovalPhrases: [String] = [
        "continua", "continua pure", "prosegui", "prosegui pure", "vai avanti", "continue", "go on", "annulla", "annullalo",
        "cancel", "keep going", "carry on", "cancel it", "cancel that",
    ]
    static let approvalPhrases: [[String]] = longestFirst(pureApprovalPhrases)
    static let runningApprovalPhrases: [[String]] = longestFirst(pureApprovalPhrases + commandApprovalPhrases)
    /// What only says to go on with the action a panel shows: the approvals without the refusals, and the action itself with nothing
    /// added to it. "Elimina" or "chiudi" alone may be another order.
    static let goAheadPhrases: [[String]] = {
        let refusals: Set<String> = ["no", "non", "nope", "nah", "don", "not"]
        var phrases = pureApprovalPhrases.filter { $0 != "do not" && !refusals.contains(words($0).first ?? "") }
        phrases += [
            "elimina pure", "cancella pure", "puoi procedere", "send", "send it", "click send", "you can send it", "delete it",
        ]
        for verb in ["invia", "manda", "spedisci"] {
            phrases += [verb, "clicca \(verb)", "premi \(verb)", "clicca su \(verb)", "premi su \(verb)", "puoi \(verb)re"]
        }
        for verb in ["invia", "manda", "spedisci", "elimina", "cancella", "puoi inviar", "puoi mandar", "puoi spedir", "puoi eliminar", "puoi cancellar"] {
            for pronoun in ["lo", "la", "li", "le"] { phrases.append(verb + pronoun) }
        }
        return longestFirst(phrases)
    }()
    /// Allowed around an approval without making it more than an approval ("ok, procedi pure per favore", "OnlySky, sì").
    static let approvalExtras: [[String]] = longestFirst([
        "per favore", "per piacere", "please", "onlysky", "only sky", "open sky", "pure", "subito", "adesso", "ora", "now",
    ])
    /// Acknowledgements: while OnlySky is in conversation, an utterance made only of these (with interjections,
    /// thanks and answer words) is `.ignore(.acknowledgement)`.
    static let acknowledgementPhrases: [[String]] = longestFirst([
        "capito", "capisco", "chiaro", "interessante", "bello", "bellissimo", "ottimo", "fantastico", "grande", "figo",
        "ho capito", "che bello", "non male", "buono a sapersi", "great", "cool", "nice", "interesting", "understood",
        "gotcha", "awesome", "perfect", "lovely", "got it", "i see", "makes sense", "fair enough", "good to know", "not bad",
        "i understand", "that s nice", "that s great", "that s good", "that s cool", "that s awesome", "that s interesting", "how nice", "very nice", "very good", "good one", "nice one", "excellent",
        "well done", "good job", "great job", "nice work", "good work",
        "thank you", "thank you very much", "thank you so much", "thanks a lot",
    ])

    // MARK: Questions to an assistant

    /// Opinion and explanation asks that start a sentence: at least `.likelyCommand`, with or without "?".
    static let opinionCues: [[String]] = [
        "secondo te", "tu che ne pensi", "tu cosa ne pensi", "che ne pensi", "cosa ne pensi", "che cosa ne pensi",
        "cosa mi consigli", "che mi consigli", "quale mi consigli", "quale conviene", "cosa conviene", "che conviene",
        "conviene", "sai chi", "sai come", "sai dove", "sai quando", "sai perche", "sai quanto", "sai quanti", "sai quante",
        "sai quale", "sai quali", "sai qual", "sai se", "sai dirmi", "sapresti", "what do you think", "what would you",
        "in your opinion", "do you think", "do you know", "which one should i", "what should i", "should i",
    ].map(words)
    /// Interrogatives that start a short question ("che ore sono?", "quanto costa?", "why doesn't this work?").
    static let questionOpeners: [[String]] = [
        "che", "cosa", "cos", "che cosa", "quanto", "quanta", "quanti", "quante", "perche", "come", "qual", "quale", "quali",
        "chi", "dove", "quando", "a che", "di che", "in che", "da quanto", "per quanto", "a quanto", "di chi", "di cosa",
        "a cosa", "per cosa", "in cosa", "what", "how", "why", "which", "who", "whose", "where", "when", "is there",
        "are there",
    ].map(words)
    /// Deictics about the screen that start a question ("questo è quello giusto?", "is this the right one?").
    static let deicticOpeners: [[String]] = [
        "questo", "questa", "questi", "queste", "quello", "quella", "quelli", "quelle", "qui", "qua", "this", "that",
        "these", "those", "the one", "the ones", "is this", "is that", "is it", "are these", "are those", "does this", "does that", "does it",
    ].map(words)
    /// Longer than this, a question with no other sign stays unsure.
    static let maxAssistantQuestionWords = 15
    /// A question with one of these is aimed at a person, or tells the speaker's own story: never promoted
    /// ("dove sei?", "che fai stasera?", "sai chi ho visto ieri?", "where are you?").
    static let personQuestionWords: Set<String> = [
        "sei", "stai", "hai", "vai", "vieni", "fai", "torni", "arrivi", "esci", "parti", "abiti", "lavori", "mangi", "dormi",
        "ti", "tuo", "tua", "tuoi", "tue", "voi", "vi", "siete", "avete", "state", "andate", "venite", "fate", "tornate",
        "uscite", "ho", "abbiamo", "avevo", "avevamo", "ero", "eravamo", "stavo", "stavamo", "your", "yours",
    ]
    static let personQuestionPhrases: [[String]] = [
        "are you", "were you", "did you", "have you", "you re", "you ve", "you were", "do you want", "do you like",
        "you guys", "didn t you", "haven t you",
    ].map(words)
    /// Whole questions that are almost always for a person ("chi è?" at the door, "che c'è?").
    static let personQuestions: Set<String> = ["chi e", "che c e", "who is it", "what s up", "whats up", "what s wrong", "how did it go"]

    // MARK: Speech while a turn runs

    /// Openers of a correction or an addition for the running task ("no, l'altro", "anche in inglese", "invece cerca…",
    /// "aspetta, prima chiudi…", "the other one"). Checked after the soft words ("no", "e", "poi", "ok") are dropped.
    static let correctionOpeners: [[String]] = [
        "l altro", "l altra", "gli altri", "le altre", "un altro", "un altra", "non quello", "non quella", "non quelli",
        "non quelle", "non questo", "non questa", "non cosi", "anche", "pure", "invece", "piuttosto", "aspetta", "un attimo",
        "un momento", "un secondo", "prima", "solo", "soltanto", "meglio", "magari", "intendevo", "volevo dire", "di nuovo",
        "il primo", "il secondo", "il terzo", "il quarto", "il quinto", "l ultimo", "la prima", "la seconda", "la terza",
        "la quarta", "la quinta", "l ultima", "i primi", "le prime", "gli ultimi", "le ultime", "quello", "quella", "quelli",
        "quelle", "questo", "questa", "questi", "queste", "piu", "meno", "actually", "instead", "also", "rather", "i meant",
        "i mean", "the other", "another", "not that", "not this", "not the", "only", "wait", "hold on", "one moment",
        "the first", "the second", "the third", "the fourth", "the fifth", "the last", "the next", "that one", "this one", "this", "these", "those", "again", "more", "less", "a second",
        "a moment", "a minute", "a sec", "hang on", "better", "maybe",
    ].map(words)
    /// How the words that drop the running task work.
    /// - firm: they drop it whatever follows ("lascia stare", "ho cambiato idea").
    /// - wavering: they drop it, but may also open a correction of it ("no aspetta, chiudi quella").
    /// - single: one word that is also a verb or an object of its own ("annulla copia", "basta cercare"): they need a
    ///   pause or a conjunction after them.
    enum DropKind { case firm, wavering, single }
    static let dropPhrases: [(words: [String], kind: DropKind)] = {
        let firm = GrammarTables.stopPhrases.sorted() + [
            "lascia stare tutto", "lascia perdere tutto", "lascialo stare", "lascialo perdere", "lasciala stare", "lasciala perdere", "ho cambiato idea", "cambio idea",
            "cambiamo idea", "non importa", "fa niente", "non fa niente", "dimenticalo", "cambia idea", "cambio di programma", "forget it",
            "forget that", "forget about it", "scratch that", "drop it", "i changed my mind", "i ve changed my mind",
            "changed my mind", "change of plans", "change of plan", "forget about that", "leave it alone", "leave that alone", "don t worry about it", "it doesn t matter",
            "doesn t matter", "on second thought", "on second thoughts",
        ]
        let wavering = ["no aspetta", "aspetta no", "anzi no", "no anzi", "no wait", "wait no", "actually no", "no hold on", "no hang on"]
        let single = GrammarTables.stopWords.union(GrammarTables.runningStopWords).sorted() + ["cambia", "cambiamo", "niente", "dimentica", "change it", "change that", "forget", "nothing"]
        let all = firm.map { (words($0), DropKind.firm) } + wavering.map { (words($0), DropKind.wavering) }
            + single.map { (words($0), DropKind.single) }
        return all.sorted { $0.0.count > $1.0.count }.map { (words: $0.0, kind: $0.1) }
    }()
    /// Skipped before the words that drop the task ("ok, lascia stare…", "OnlySky, no aspetta…").
    static let dropLeadIns: [[String]] = longestFirst(Array(pausePhrases)) + requestPrefixes.filter { [.soft, .polite, .named, .greeting].contains($0.kind) }.map(\.words)
        + ["si", "ma", "pero", "anzi", "actually", "oh", "ah", "beh"].map(words)
    /// Skipped between them and the new request ("lascia stare, ora apri…").
    static let dropFollowers: [[String]] = longestFirst(Array(pausePhrases)) + requestPrefixes.filter { $0.kind == .soft }.map(\.words)
        + ["ed", "ma", "pero", "anzi", "piuttosto", "invece", "instead", "rather"].map(words)
    /// "lascia stare la mail, apri…": at most this many words name what is dropped.
    static let maxDroppedObjectWords = 6
    static let conjunctions: Set<String> = ["e", "ed", "and", "poi", "then"]
    /// Words that lean on the running task: after a wavering opener the sentence corrects it ("no aspetta, chiudi quella").
    static let leaningWords: Set<String> = [
        "quello", "quella", "quelli", "quelle", "questo", "questa", "questi", "queste", "altro", "altra", "altri", "altre", "anche",
        "pure", "that", "this", "those", "these", "it", "one", "other", "another", "also", "too",
    ]
    /// The same as an attached pronoun ("aprilo in Chrome").
    static let leaningForms: Set<String> = Set(italianVerbs.flatMap { verb in
        ["lo", "la", "li", "le", "ne", "gli", "melo", "mela", "meli", "mele", "mene"].map { verb.imperative + $0 }
    }).union(roomVerbs.flatMap { verb in ["lo", "la", "li", "le"].map { verb.imperative + $0 } })
    /// "basta cercare", "lascia perdere cercarlo": what to stop doing, not a new request.
    static let infinitiveForms: Set<String> = Set(italianVerbs.flatMap { verb in
        [verb.infinitive] + clitics.map { String(verb.infinitive.dropLast()) + $0 }
    })

    /// Whole-utterance "wait a moment" requests (see `OpenMicFilter.isPauseRequest`).
    static let pausePhrases: Set<String> = [
        "aspetta", "aspetta aspetta", "aspetta un attimo", "aspetta un momento", "aspetta un secondo", "aspetta un attimino",
        "un attimo", "un attimino", "un momento", "un secondo", "un attimo solo", "solo un attimo", "solo un momento",
        "attendi", "attendi un attimo", "wait", "wait wait", "wait a moment", "wait a second", "wait a minute", "hold on",
        "hold on a second", "one moment", "one second", "just a moment", "just a second", "just a minute", "hold on a minute", "hold on a moment", "hang on", "hang on a second",
        "hang on a minute", "hang on a moment", "one sec", "wait a sec", "just a sec", "one minute", "wait a bit",
    ]

    /// The same, alone, while a task runs; before anything else they are for what plays (`SoundPhrases`).
    static let pauseCommands: Set<String> = ["pausa", "metti in pausa", "pause"]

    // MARK: Vocatives

    /// Single words that can start a sentence before a comma without being a name ("Guarda, …", "Perfetto, …").
    /// Any other single word before a comma at the start ("Marco, …", "Google, …") counts as calling someone else:
    /// the question or follow-up after it is not promoted.
    static let nonVocativeWords: Set<String> = {
        var known: Set<String> = [
            "guarda", "guardi", "vedi", "sai", "tipo", "comunque", "insomma", "praticamente", "infatti", "davvero",
            "veramente", "look", "listen", "so", "well", "anyway", "really", "oh", "hey", "no", "si", "anzi", "oppure",
        ]
        known.formUnion(OpenMicEnglish.openingWords)
        known.formUnion(OpenMicEnglish.pausedLeads.filter { $0.count == 1 }.map { $0[0] })
        known.formUnion(OpenMicEnglish.objectVerbs)
        known.formUnion(OpenMicEnglish.roomVerbForms.keys)
        for phrase in easedPrefixes.map(\.words) + runningApprovalPhrases + acknowledgementPhrases + correctionOpeners
            + questionOpeners + deicticOpeners where phrase.count == 1 {
            known.insert(phrase[0])
        }
        return known.union(interjections).union(thanks).union(answerWords).union(oneWordRequests).union(verbForms).union(roomVerbForms.keys)
    }()
    /// Articles, possessives and prepositions: the word after one is mentioned, not called ("sono a Milano", "mia mamma").
    static let connectors: Set<String> = GrammarTables.articles.union([
        "a", "ad", "al", "allo", "alla", "ai", "agli", "alle", "di", "del", "dello", "della", "dei", "degli", "delle", "da", "dal",
        "dalla", "in", "nel", "nella", "con", "col", "su", "sul", "sulla", "per", "tra", "fra", "e", "o", "tuo", "tua", "suo", "sua",
        "nostro", "nostra", "to", "at", "of", "from", "with", "on", "for", "and", "or", "your", "his", "her", "our",
    ])
    /// Words that are surely not the name of a person being called. Wider than `nonVocativeWords`: it only decides what is admitted more easily, so `nonVocativeWords` keeps the older verdicts as they were.
    static let notNames: Set<String> = {
        var known = nonVocativeWords.union(connectors).union(timeWords).union(talkLeadIns).union(aboutOnlySkyVerbs)
            .union(["non", "ci", "ti", "vi", "ne", "se", "tu", "voi", "gia", "mica", "almeno", "sky", "you", "it", "if"])
        known.formUnion(GrammarTables.websiteNames)
        for phrase in statementOpeners + GrammarTables.appAliases.keys.map(words) where phrase.count == 1 { known.insert(phrase[0]) }
        return known
    }()
    /// How people are called without a name.
    static let callingWords: Set<String> = [
        "mamma", "papa", "babbo", "nonna", "nonno", "zia", "zio", "amore", "tesoro", "ragazzi", "ragazze", "signora",
        "signore", "signor", "dottore", "dottoressa", "prof", "professore", "professoressa", "capo", "bro", "mom", "dad",
        "honey", "darling", "guys", "man", "dude", "sir", "madam", "everyone", "mommy", "mummy", "mum", "daddy", "grandma", "grandpa", "granny", "sweetie", "sweetheart",
    ]

    // MARK: Stop listening

    static let stopListeningPhrases: Set<String> = [
        "smetti di ascoltare", "smetti di ascoltarmi", "smettila di ascoltare", "smettila di ascoltarmi", "non ascoltare piu",
        "non ascoltarmi piu", "disattiva l ascolto", "disattiva ascolto", "disattiva il microfono", "disattiva microfono",
        "spegni l ascolto", "spegni ascolto", "spegni il microfono", "spegni microfono", "chiudi il microfono",
        "stop ascolto", "stop ascoltare", "basta ascoltare", "metti in pausa l ascolto", "stop listening",
        "stop listening to me", "turn off the microphone", "turn off the mic", "turn the microphone off", "turn the mic off", "turn off your microphone", "turn off your mic",
        "turn your microphone off", "turn your mic off", "switch off the microphone", "switch off the mic", "switch the microphone off", "switch the mic off",
        "disable the microphone", "disable the mic", "mute the microphone", "mute the mic", "close the microphone", "turn off listening", "don t listen to me anymore",
        "don t listen anymore", "pause listening",
    ]
    /// Optional words around a stop-listening phrase, besides the grammar's politeness fillers.
    static let stopListeningLeading: [[String]] = OnlySkyName.spoken.map(words)
    static let stopListeningTrailing: [[String]] = ["per ora", "adesso", "ora", "for now", "now"].map(words)

    static func words(_ phrase: String) -> [String] {
        phrase.split(separator: " ").map(String.init)
    }

    /// Phrases as word lists, longest first (so "vai pure" wins over "vai").
    static func longestFirst(_ phrases: [String]) -> [[String]] {
        phrases.map(words).sorted { $0.count > $1.count }
    }
}
