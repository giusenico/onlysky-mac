// OnlySkyCore — what is said to something that rings: «ok», «grazie», «sono sveglio», "got it". On their own these words order nothing: they count only
// while it rings, and the ones that anybody says to anybody only when they are for it (`Session+Ring`). And what puts it off, while it rings or right
// after: «rimanda di cinque minuti», «altri dieci minuti», "snooze".
import Foundation

public enum RingPhrases {
    public enum Answer: Sendable {
        /// «Ok», «va bene», «ora»: people say it to each other all the time.
        case everyday
        /// «Sono sveglio», «basta», «spegnila».
        case clear
    }

    /// All of `utterance` says that it was heard, or that it should be quiet. Nil: it does not.
    public static func answer(_ utterance: String) -> Answer? {
        var rest = TextNormalizer.words(utterance)[...]
        guard !rest.isEmpty else { return nil }
        var answer = Answer.everyday
        // «Ok ok, grazie, sono sveglio»
        while !rest.isEmpty {
            let (usual, plain) = (everyday.opening(rest)?.count ?? 0, clear.opening(rest)?.count ?? 0)
            guard max(usual, plain) > 0 else { return nil }
            // «Adesso basta» is more than an «adesso».
            if plain > usual { answer = .clear }
            rest = rest.dropFirst(max(usual, plain))
        }
        return answer
    }

    public struct PutOff: Sendable, Equatable {
        public let seconds: Int
        /// «Più tardi», «non ora», «rimanda», and no more: that may be about anything.
        public let isVague: Bool
    }

    /// How much later it is to ring again; five minutes for «rimanda» alone. Nil: `utterance` is about something else.
    public static func snooze(_ utterance: String) -> PutOff? {
        // The full stop keeps the last word: «mezz'ora» does not end with a «now».
        var words = BoardPhrases.withoutCourtesy(TextNormalizer.words(utterance) + ["."]).dropLast()
        while let courtesy = PlainAlert.closing.first(where: { words.count > $0.count && words.suffix($0.count).elementsEqual($0) }) { words = words.dropLast(courtesy.count) }
        let putsOff = puttingOff.opening(words), again = putsOff == nil ? againIndex.opening(words) : nil
        words = words.dropFirst((putsOff ?? again)?.count ?? 0)
        let rest = words.filter { !more.contains($0) && !linking.contains($0) }
        if putsOff != nil, rest.isEmpty { return PutOff(seconds: 300, isVague: words.isEmpty) }
        guard putsOff != nil || again.map(same.contains) == true || words.contains(where: more.contains) else { return nil }
        // «Un altro minuto», «un'altra mezz'ora», "another hour"; «rimanda di dieci».
        let sayings = [rest, ["un"] + rest, ["a"] + rest, Array(rest.dropFirst())] + (putsOff == nil ? [] : [rest + ["minuti"]])
        return sayings.lazy.compactMap { words in SpokenTime.duration(words[...]).flatMap { $0.count == words.count ? PutOff(seconds: $0.seconds, isVague: false) : nil } }.first
    }

    private static let puttingOff = PhraseIndex(EnglishSpeech.phrases([
        "rimanda", "rimandala", "rimandalo", "rimandiamo", "posticipa", "posticipala", "posticipalo", "ritarda", "ritardala", "ritardalo", "piu tardi", "ricordamelo piu tardi", "ricordamelo dopo", "svegliami piu tardi", "non adesso", "non ora",
        "snooze", "snooze it", "snooze that", "postpone", "postpone it", "delay it", "put it off", "later", "remind me later", "wake me up later", "wake me later", "not now",
    ]))
    /// With no more said than how long, these mean the one that has just rung.
    private static let same = EnglishSpeech.phrases(["ricordamelo", "ricordamelo di nuovo", "risvegliami", "richiamami", "remind me", "remind me again", "wake me up again", "wake me again", "ring again"])
    private static let againIndex = PhraseIndex(same + EnglishSpeech.phrases([
        "svegliami", "avvisami", "suona", "fammi dormire", "lasciami dormire", "lasciami", "dammi", "mi servono", "aspetta", "wake me up", "wake me", "ring", "let me sleep", "let me have", "give me", "I need", "wait",
    ]))
    private static let more: Set<String> = ["altri", "altre", "altro", "altra", "ancora", "nuovo", "piu", "more", "another", "again"]
    private static let linking: Set<String> = [
        "di", "fra", "tra", "per", "in", "for", "by", "solo", "just", "only", "il", "la", "lo", "l", "the", "it", "that", "timer", "sveglia", "promemoria", "avviso", "alarm", "reminder", "alert",
    ]

    private static let everyday = PhraseIndex(EnglishSpeech.phrases([
        "ok", "okay", "okey", "va bene", "va bene cosi", "bene", "d accordo", "perfetto", "capito", "ho capito", "sentito", "ho sentito", "ti ho sentito", "lo so", "fatto", "si", "si si", "a posto", "tutto a posto", "ricevuto",
        "grazie", "grazie mille", "ci sono", "eccomi", "arrivo", "adesso", "ora", "dai", "ehi", "onlysky", "only sky", "open sky", "per favore",
        "all right", "alright", "fine", "yes", "yeah", "yep", "got it", "I got it", "I've got it", "I hear you", "I heard you", "heard you", "I heard it", "I know", "noted", "done", "perfect", "good",
        "thanks", "thank you", "thanks a lot", "I'm coming", "coming", "please", "hey", "now",
    ]))
    private static let clear = PhraseIndex(EnglishSpeech.phrases([
        "basta", "basta cosi", "adesso basta", "ora basta", "basta suonare", "silenzio", "fai silenzio", "zitto", "zitta", "stai zitto", "sta zitto", "stai zitta", "sta zitta", "smettila", "smetti", "smettila di suonare", "smetti di suonare",
        "non suonare piu", "spegni", "spegnilo", "spegnila", "spegniti", "ferma", "fermalo", "fermala", "fermati", "spegni il suono", "ferma il suono", "togli il suono", "spegni la suoneria", "ferma la suoneria",
        "sono sveglio", "sono sveglia", "sono gia sveglio", "sono gia sveglia", "mi sono svegliato", "mi sono svegliata", "sono in piedi", "mi alzo", "adesso mi alzo", "ora mi alzo", "mi sto alzando",
        "that's enough", "enough", "stop", "stop it", "stop that", "stop ringing", "stop the ringing", "stop the sound", "stop the noise", "quiet", "be quiet", "silence", "shush", "hush", "shut up",
        "turn it off", "turn that off", "switch it off", "shut it off", "I'm up", "I am up", "I'm awake", "I am awake", "I'm getting up",
    ]))
}
