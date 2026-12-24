// OnlySkyCore — how fast OnlySky moves, in the owner's words («vai più veloce», «vai più piano», «torna alla tua velocità normale»).
//
// As `BarPhrases`: every word of the sentence must be of this small vocabulary, with a verb said to OnlySky («vai», «muoviti») or its pointer
// or speed named. A video, a game, a voice or a page have a speed too: one word about them and it is a request like any other.

public enum PaceCommand: Equatable, Sendable { case faster, slower, standard }

public enum PacePhrases {
    /// What `utterance` asks of OnlySky's pace; nil when it is about anything else.
    public static func command(_ utterance: String) -> PaceCommand? {
        let all = TextNormalizer.words(utterance)
        if let english = EnglishPace.command(all) { return english }
        guard !EnglishOwnWords.isOfTheSpeaker(all) else { return nil }
        let words = BoardPhrases.withoutCourtesy(all)
        guard !words.isEmpty, words.count <= maxWords, words.allSatisfy(vocabulary.contains) else { return nil }
        let said = Set(words)
        let itsSpeed = !said.isDisjoint(with: speed) && !said.isDisjoint(with: its)
        let itsPointer = !said.isDisjoint(with: pointer)
        guard !said.isDisjoint(with: toItself) || itsSpeed || (itsPointer && !said.isDisjoint(with: moving)) else { return nil }

        var asked: Set<PaceCommand> = []
        for (index, word) in words.enumerated() {
            guard let command = fast.contains(word) ? PaceCommand.faster : slow.contains(word) ? .slower : nil else { continue }
            // «Più in fretta».
            let before = words[..<index].last { $0 != "in" }
            switch before {
            case "piu": asked.insert(command)
            case "meno", "troppo": asked.insert(command == .faster ? .slower : .faster)
            default: return nil
            }
        }
        if !said.isDisjoint(with: ["faster", "quicker"]) { asked.insert(.faster) }
        if said.contains("slower") { asked.insert(.slower) }
        // «Abbassa il cursore» moves it.
        let isOfSpeed = itsSpeed || (itsPointer && !said.isDisjoint(with: speed))
        if !said.isDisjoint(with: isOfSpeed ? raising : itsPointer ? quickening : []) { asked.insert(.faster) }
        if !said.isDisjoint(with: isOfSpeed ? lowering : itsPointer ? slowing : []) { asked.insert(.slower) }
        if !said.isDisjoint(with: speed), !said.isDisjoint(with: usual) { asked.insert(.standard) }
        return asked.count == 1 ? asked.first : nil
    }

    /// Of a `command`: it cannot be about what is playing on the screen, as «vai più veloce» can.
    public static func namesItself(_ utterance: String) -> Bool {
        EnglishPace.namesItself(TextNormalizer.words(utterance)) || command(utterance) != nil && !Set(TextNormalizer.words(utterance)).isDisjoint(with: only.union(its).union(pointer))
    }

    /// Whether `task` is about something with a speed of its own: «vai più veloce» may then be about that.
    public static func isAboutSomethingThatPlays(_ task: String) -> Bool {
        !Set(TextNormalizer.words(task)).isDisjoint(with: playing)
    }

    // MARK: - Words

    private static let maxWords = 10
    private static let only: Set<String> = ["muoviti", "muoverti", "lavora", "lavorare", "agisci", "agire"]
    private static let toItself: Set<String> = only.union(["vai", "andare", "procedi", "procedere", "go"])
    private static let its: Set<String> = ["tua", "your"]
    private static let speed: Set<String> = ["velocita", "speed"]
    private static let pointer: Set<String> = ["puntatore", "cursore", "pointer"]
    private static let moving: Set<String> = raising.union(lowering).union(["muovi", "muovere", "sposta", "spostare", "move"])
    private static let quickening: Set<String> = ["velocizza", "accelera"]
    private static let slowing: Set<String> = ["rallenta"]
    private static let raising: Set<String> = quickening.union(["aumenta", "alza"])
    private static let lowering: Set<String> = slowing.union(["diminuisci", "riduci", "abbassa"])
    private static let usual: Set<String> = ["normale", "solita", "prima", "normal", "usual"]
    private static let fast: Set<String> = ["veloce", "velocemente", "svelto", "svelta", "rapido", "rapida", "rapidamente", "fretta"]
    private static let slow: Set<String> = ["piano", "lento", "lenta", "lentamente", "calma"]
    private static let fillers: Set<String> = [
        "un", "po", "pochino", "ancora", "molto", "sempre", "piu", "meno", "troppo", "con", "in", "d", "da", "ora", "poi", "adesso", "per", "favore", "a", "alla", "la", "il", "di", "del",
        "torna", "tornare", "e", "at", "to", "the", "bit", "little", "much", "back", "from", "now", "on", "faster", "quicker", "slower",
    ]
    private static let vocabulary: Set<String> = fillers.union(toItself).union(its).union(speed).union(pointer).union(moving).union(usual).union(fast).union(slow)
    private static let playing: Set<String> = [
        "video", "film", "filmato", "canzone", "canzoni", "musica", "brano", "brani", "playlist", "podcast", "audiolibro", "audio", "radio", "registrazione", "animazione",
        "youtube", "netflix", "spotify", "vlc", "gioco", "giochi", "gioca", "giocare", "giochiamo", "partita", "game", "play", "song", "movie", "music",
        "playing", "watch", "match", "games", "songs", "movies", "videos", "audiobook", "audiobooks", "podcasts", "episode", "track", "album", "clip", "trailer", "recording", "animation", "stream",
    ]
}
