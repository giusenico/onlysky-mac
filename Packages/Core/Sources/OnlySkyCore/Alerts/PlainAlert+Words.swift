// OnlySkyCore — the words of the alerts that need no model (`PlainAlert`), and what is asked of the timers there are.
import Foundation

extension PlainAlert {
    static let closing = EnglishSpeech.phrases(["grazie", "per favore", "per piacere", "per cortesia", "please", "thanks", "thank you", "for me", "onlysky"])
    static let settingVerbs = EnglishSpeech.phrases([
        "metti", "mettimi", "mettere", "mettermi", "imposta", "impostami", "impostare", "avvia", "avviami", "avviare", "fai partire", "fammi partire", "far partire", "parti con", "fai", "fammi", "crea", "punta", "dammi",
        "set", "set me", "start", "start me", "make", "make me", "give me", "create", "run", "begin", "put on",
    ])
    static let timerNouns = EnglishSpeech.phrases(["timer", "conto alla rovescia", "countdown", "countdown timer"])
    static let tellingVerbs: [(phrase: [String], purpose: Purpose)] = {
        let telling = [
            "avvisami", "avvisarmi", "mi avvisi", "avvisi", "avvertimi", "avvertirmi", "mi avverti", "dimmelo", "me lo dici", "fammelo sapere", "fammi sapere", "farmi sapere", "notificami", "segnalamelo", "fammi un fischio",
            "let me know", "tell me", "notify me", "alert me", "warn me", "ping me", "give me a shout",
        ]
        let waking = ["svegliami", "svegliarmi", "mi svegli", "wake me up", "wake me", "wake us up"]
        return EnglishSpeech.phrases(telling).map { ($0, .tell) } + EnglishSpeech.phrases(waking).map { ($0, .wake) }
    }()
    static let reminding = EnglishSpeech.phrases(["ricordami", "ricordarmi", "mi ricordi", "ricordamelo", "remind me"])
    static let openers = EnglishSpeech.phrases(["quando", "appena", "non appena", "se", "una volta che", "when", "whenever", "once", "as soon as", "the moment", "if"]) + AlertPhrases.every
    static let hourOpeners = EnglishSpeech.phrases(["sono le", "è l'", "è", "it's", "it is"])
    /// In what is to be said, or in the name of a timer: something else to wait for.
    static let waiting: Set<String> = ["quando", "appena", "se", "finche", "mentre", "when", "whenever", "once", "if", "until", "while", "unless", "domani", "dopodomani", "tomorrow", "lunedi", "martedi", "mercoledi", "giovedi", "venerdi", "sabato", "domenica", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    static let questions: Set<String> = ["cosa", "chi", "dove", "come", "perche", "quale", "quali", "quanto", "quanti", "what", "who", "where", "how", "why", "which"]
    static let saying: Set<String> = [
        "dire", "dirgli", "dirle", "dirglielo", "dirlo", "scrivere", "scrivergli", "scriverle", "rispondere", "rispondergli", "risponderle", "avvisare", "avvertire", "chiedere", "chiedergli", "chiederle", "ricordare", "mandare",
        "tell", "say", "write", "reply", "answer", "text", "email", "ask", "message", "let", "warn", "remind",
    ]
    static let reporting: Set<String> = ["che", "di", "se", "that", "if", "whether", "i", "we"]
    static let prepositions = [
        ("dell'", "l'"), ("dell’", "l’"), ("della ", "la "), ("dello ", "lo "), ("delle ", "le "), ("degli ", "gli "), ("del ", "il "), ("dei ", "i "), ("di ", ""), ("che ", ""), ("to ", ""), ("that ", ""), ("about ", ""), ("of ", ""),
    ]

    /// One download, whichever it is: a name, or several of them, is for who can look.
    static let downloads: Set<String> = [
        "finisce il download", "il download finisce", "il download e finito", "e finito il download", "il download ha finito", "ha finito il download", "termina il download", "il download termina", "il download e terminato",
        "e terminato il download", "il download e completo", "il download e completato", "si completa il download", "finisce di scaricare", "ha finito di scaricare", "ho finito di scaricare",
        "the download finishes", "the download ends", "the download is done", "the download is finished", "the download has finished", "the download is over", "the download is complete", "the download completes", "my download finishes",
        "my download is done", "my download is finished", "it finishes downloading", "it s done downloading",
    ]
    static let sounds: [String: AwaitedSound] = {
        let words: [(AwaitedSound, [String])] = [
            (.clap, ["batto le mani", "batto una volta le mani", "sbatto le mani", "senti battere le mani", "qualcuno batte le mani", "applaudo", "faccio un applauso", "senti un applauso", "i clap", "i clap my hands", "you hear a clap", "someone claps"]),
            (.knock, ["bussano", "qualcuno bussa", "bussano alla porta", "qualcuno bussa alla porta", "busso", "senti bussare", "someone knocks", "somebody knocks", "someone knocks on the door", "someone knocks at the door", "i knock", "there s a knock at the door"]),
            (.doorbell, ["suona il campanello", "il campanello suona", "suonano alla porta", "suonano il campanello", "qualcuno suona alla porta", "suona il citofono", "the doorbell rings", "the bell rings", "someone rings the bell", "someone rings the doorbell", "somebody rings the doorbell"]),
            (.phone, ["suona il telefono", "il telefono suona", "squilla il telefono", "il telefono squilla", "the phone rings", "my phone rings"]),
            (.alarm, ["suona la sveglia", "la sveglia suona", "suona l allarme", "l allarme suona", "the alarm goes off", "an alarm goes off", "the alarm rings"]),
            (.dog, ["abbaia il cane", "il cane abbaia", "senti il cane", "the dog barks", "my dog barks"]),
            (.cat, ["miagola il gatto", "il gatto miagola", "the cat meows", "my cat meows"]),
            (.whistle, ["fischio", "faccio un fischio", "i whistle"]),
            (.fingerSnap, ["schiocco le dita", "faccio schioccare le dita", "i snap my fingers", "i snap"]),
            (.babyCrying, ["piange il bambino", "il bambino piange", "piange la bambina", "la bambina piange", "piange il neonato", "the baby cries", "the baby starts crying", "the baby is crying"]),
        ]
        return Dictionary(words.flatMap { sound, clauses in clauses.map { ($0, sound) } }) { first, _ in first }
    }()

    struct AppPattern: Sendable {
        let before: [String]
        let after: [String]
    }

    /// Around the name of an app, and whether it opens.
    static let apps: [(AppPattern, Bool)] = {
        func pattern(_ text: String) -> AppPattern {
            let sides = text.split(separator: "_", omittingEmptySubsequences: false).map { TextNormalizer.words(String($0)) }
            return AppPattern(before: sides[0], after: sides[1])
        }
        let quits = ["si chiude _", "_ si chiude", "chiudo _", "esco da _", "viene chiuso _", "_ viene chiuso", "_ closes", "_ quits", "i close _", "i quit _", "_ is closed"]
        let opens = ["si apre _", "_ si apre", "apro _", "si avvia _", "_ si avvia", "avvio _", "lancio _", "viene aperto _", "_ viene aperto", "_ opens", "i open _", "_ launches", "i launch _"]
        return quits.map { (pattern($0), false) } + opens.map { (pattern($0), true) }
    }()
    /// «Si chiude la porta», "my window closes": no name begins or goes on so.
    static let notNames: Set<String> = [
        "il", "lo", "la", "i", "gli", "le", "un", "una", "uno", "questo", "questa", "quel", "quella", "the", "a", "an", "this", "that", "my", "it", "e", "ed", "and", "o", "or", "di", "del", "della", "of", "non", "not", "tutto", "everything", "finestra", "window", "file", "scheda", "tab",
    ]
}

/// «Quanto manca?», «ferma il timer», «annulla la sveglia»: for the session to take only while there is one.
public enum TimerCommand: Equatable, Sendable {
    public enum Kind: Sendable { case timer, wake, reminder }

    case howLong
    /// One of them: what it was said to be about, nil when there is only one to mean.
    case remove(Kind, String?)
    case removeAll(Kind)

    public init?(_ utterance: String) {
        let words = BoardPhrases.withoutCourtesy(TextNormalizer.words(utterance))
        guard (2...10).contains(words.count) else { return nil }
        if Self.asking.contains(words.joined(separator: " ")) {
            self = .howLong
            return
        }
        guard let verb = Self.removing.first(where: { words.starts(with: $0) }), Set(words).isDisjoint(with: AlertPhrases.joining) else { return nil }
        let rest = words.dropFirst(verb.count)
        guard let at = rest.firstIndex(where: { Self.nouns[$0] != nil }), let (kind, several) = Self.nouns[rest[at]] else { return nil }
        let before = rest[..<at].filter { !Self.determiners.contains($0) }, after = rest[(at + 1)...]
        // «I timer», «tutte le sveglie»
        if several == true || !Self.all.isDisjoint(with: rest[..<at]) {
            guard before.isEmpty, after.isEmpty else { return nil }
            self = .removeAll(kind)
        } else if after.isEmpty {
            guard before.count <= 4 else { return nil }
            self = .remove(kind, before.isEmpty ? nil : before.joined(separator: " "))
        } else {
            guard before.isEmpty, AlertPhrases.about.contains(after.first ?? "") else { return nil }
            self = .remove(kind, after.joined(separator: " "))
        }
    }

    /// `partial`, one word so far, may turn out to remove an alert or a timer: «annulla…», "stop…". `hasTimer`: a task is stopped with the words that
    /// stop one, and with nothing to stop they are the task's.
    public static func mayOpen(_ partial: String, hasTimer: Bool) -> Bool {
        let words = BoardPhrases.withoutCourtesy(TextNormalizer.words(partial))
        return words.count == 1 && (["annulla", "cancel"].contains(words[0]) || hasTimer && ["ferma", "stop"].contains(words[0]))
    }

    /// Whether it can be of several, by the word alone: «timer» and «promemoria» are the same for one and for many.
    private static let nouns: [String: (kind: Kind, several: Bool?)] = [
        "timer": (.timer, nil), "timers": (.timer, true), "sveglia": (.wake, nil), "sveglie": (.wake, true), "alarm": (.wake, nil), "alarms": (.wake, true),
        "promemoria": (.reminder, nil), "reminder": (.reminder, nil), "reminders": (.reminder, true),
    ]
    private static let determiners = AlertPhrases.determiners.union(["la", "le", "quella", "quelle", "questa", "queste", "tutte", "mia", "mie"])
    private static let all: Set<String> = ["i", "le", "tutti", "tutte", "all", "every"]
    private static let removing = AlertPhrases.removing + EnglishSpeech.phrases(["spegni", "spegnere", "interrompi", "blocca", "basta con", "end", "kill"])
    private static let asking: Set<String> = {
        let bare = [
            "quanto manca", "quanto tempo manca", "quanto resta", "quanto tempo resta", "quanto rimane", "quanto tempo rimane", "quanto c e ancora",
            "how long is left", "how long left", "how much time is left", "how much time left", "how much time do i have", "how much time do i have left", "how much longer", "how long have i got", "how long have i got left", "time left",
        ]
        let named = ["al timer", "sul timer", "allo scadere del timer", "alla fine del timer", "on the timer", "on my timer", "for the timer"]
        return Set(bare + bare.flatMap { ask in named.map { ask + " " + $0 } } + ["a punto e il timer", "a che punto e il timer", "che punto e il timer", "punto e il timer", "come va il timer", "how s the timer doing", "how s the timer", "check the timer"])
    }()
}
