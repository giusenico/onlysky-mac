// OnlySkyCore — «alza il volume», «volume al 30», «togli l'audio», «metti in pausa la musica», «prossima canzone», "turn it down a bit", "skip
// this song": the Mac's sound (`SoundKey`), with no model.
//
// The volume is read as `PacePhrases` reads the pace: every word must be of a small vocabulary. All of them are said to people as well.
import OnlySkyContract

public enum SoundPhrases {
    /// What `words`, without courtesies, ask of the sound. `asked`: after «puoi», where the verb is an infinitive.
    static func key(_ words: [String], asked: Bool = false) -> SoundKey? {
        let phrase = words.joined(separator: " ")
        if let key = (asked ? askedFor : fixed)[phrase] { return key }
        // Most sentences end here.
        guard !nouns.isDisjoint(with: words) || turnsIt.contains(where: { words.starts(with: $0) }) else { return nil }
        // «Metti su la musica del mare»: to be played, not raised.
        if puttingOn.contains(where: { words.starts(with: $0) }), volumeNouns.isDisjoint(with: words) { return nil }
        return volume(phrase, asked: asked)
    }

    // MARK: - Volume

    /// A sixteenth of the whole, as the key of a keyboard does, is hardly heard.
    private static let usual = 12, little = 6, lot = 30

    private static func volume(_ phrase: String, asked: Bool) -> SoundKey? {
        var rest = " \(phrase) "
        func take(_ phrases: [String]) -> Bool {
            guard let found = phrases.lazy.compactMap({ rest.range(of: " \($0) ") }).first else { return false }
            rest.replaceSubrange(found, with: " ")
            return true
        }
        var level = levels.first { take($0.phrases) }?.percent
        let step = take(littles) ? little : take(lots) ? lot : usual
        _ = take(percent) || take(["di piu"])
        var points: Int?
        var words = rest.split(separator: " ").map(String.init)
        if level == nil, let index = words.firstIndex(where: { value($0) != nil }), let value = value(words[index]) {
            let before = index > 0 ? words[index - 1] : ""
            if ["di", "del", "by"].contains(before) {
                points = value
            } else {
                // «Volume 2» is a book.
                guard value >= 10 || settingWords.contains(before) else { return nil }
                level = value
            }
            words.remove(at: index)
        }
        rest = " \(words.joined(separator: " ")) "
        // «Più basso» before «più».
        let down = take(downs + (asked ? askedDowns : [])), up = take(ups + (asked ? askedUps : []))
        guard !(up && down), rest.split(separator: " ").allSatisfy({ vocabulary.contains(String($0)) || asked && askedSetting.contains(String($0)) }) else { return nil }
        if let level { return 0...100 ~= level ? .setVolume(level) : nil }
        guard up || down else { return nil }
        let change = points ?? step
        return 1...100 ~= change ? .changeVolume(up ? change : -change) : nil
    }

    private static func value(_ word: String) -> Int? {
        if word.allSatisfy({ $0.isASCII && $0.isNumber }) { return Int(word) }
        return tens[word] ?? KeyPhrases.numbers[word].flatMap { $0 > 1 ? $0 : nil }
    }

    private static func longest(_ phrases: [String]) -> [String] { phrases.sorted { $0.count > $1.count } }

    private static let nouns: Set<String> = ["volume", "audio", "suono", "sound", "musica", "music", "louder", "quieter"]
    private static let volumeNouns: Set<String> = ["volume", "audio", "suono", "sound"]
    private static let puttingOn = [["metti", "su"], ["mettimi", "su"], ["mettere", "su"], ["mettermi", "su"]]
    private static let turnsIt = [["turn", "it"], ["make", "it"]]
    private static let levels: [(percent: Int, phrases: [String])] = [
        (100, longest(["al massimo", "a palla", "massimo", "to the max", "all the way up", "to maximum", "to full", "maximum", "full", "max"])), (50, longest(["a meta", "to half", "halfway", "half"])),
        (little, longest(["al minimo", "minimo", "to the minimum", "to minimum", "minimum"])), (0, longest(["a zero", "to zero", "all the way down"])),
    ]
    private static let littles = longest(["un po", "di poco", "poco", "un pochino", "un pochettino", "un pelo", "un filo", "leggermente", "appena", "a bit", "a little", "a little bit", "a touch", "slightly", "just a bit", "just a little"])
    private static let lots = longest(["di molto", "molto", "tanto", "di tanto", "parecchio", "un bel po", "un sacco", "a lot", "much", "way", "quite a bit"])
    private static let percent = longest(["per cento", "percento", "percent", "per cent", "punti", "points"])
    private static let settingWords: Set<String> = ["al", "a", "to", "at"]
    private static let ups = longest(["alza", "alzi", "alzami", "aumenta", "aumenti", "piu alto", "piu alta", "piu forte", "piu su", "tira su", "tirami su", "piu", "su", "up", "raise", "increase", "louder", "higher"])
    private static let downs = longest(["abbassa", "abbassi", "abbassami", "diminuisci", "riduci", "piu basso", "piu bassa", "piu piano", "meno forte", "piu giu", "tira giu", "tirami giu", "meno", "giu", "down", "lower", "decrease", "reduce", "quieter", "softer"])
    private static let askedUps = ["alzare", "aumentare"], askedDowns = ["abbassare", "diminuire", "ridurre"]
    private static let askedSetting: Set<String> = ["mettere", "impostare", "portare"]
    private static let vocabulary: Set<String> = [
        "volume", "audio", "suono", "sound", "musica", "music", "il", "lo", "l", "la", "di", "del", "della", "a", "al", "mac", "computer", "ancora", "metti", "mettimi", "imposta", "porta", "tieni", "fai",
        "the", "of", "on", "my", "turn", "it", "make", "set", "put", "to", "at", "by", "that", "even", "bring",
    ]
    private static let tens: [String: Int] = [
        "quindici": 15, "venti": 20, "venticinque": 25, "trenta": 30, "trentacinque": 35, "quaranta": 40, "quarantacinque": 45, "cinquanta": 50, "sessanta": 60, "settanta": 70, "settantacinque": 75, "ottanta": 80, "novanta": 90, "cento": 100,
        "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90,
    ]

    // MARK: - Fixed phrases

    private static func table(_ entries: [([String], SoundKey)]) -> [String: SoundKey] {
        Dictionary(entries.flatMap { phrases, key in phrases.map { ($0, key) } }) { first, _ in first }
    }

    private static let playing = ["la musica", "la canzone", "il brano", "il video", "il film", "il podcast", "la riproduzione", "la playlist"]
    private static let thePlaying = ["the music", "the song", "the track", "the video", "the movie", "the podcast", "the playback", "the playlist", "this song", "this video", "playback", "music"]
    private static let song = ["canzone", "traccia"], piece = ["brano", "pezzo"]
    private static let songs = ["song", "track"]

    private static let fixed = table([
        (["piu forte"], .changeVolume(usual)), (["un po piu forte", "un pochino piu forte"], .changeVolume(little)), (["meno forte"], .changeVolume(-usual)), (["un po meno forte", "un pochino meno forte"], .changeVolume(-little)),
        (["muto", "metti muto", "metti in muto", "metti il muto", "silenzia", "silenzia tutto", "silenzia il mac", "silenzia il computer", "silenzia l audio", "togli l audio", "togli il volume", "togli il suono", "disattiva l audio", "spegni l audio",
          "azzera il volume", "mute", "mute it", "mute the sound", "mute the audio", "mute the volume", "mute the mac", "mute my mac", "mute the computer", "turn the sound off", "turn off the sound"], .mute),
        (["togli il muto", "leva il muto", "togli il silenzioso", "riattiva l audio", "riattiva il volume", "riattiva il suono", "rimetti l audio", "rimetti il volume", "riaccendi l audio", "unmute", "unmute it", "unmute the sound", "unmute the audio", "unmute the volume",
          "unmute the mac", "unmute my mac", "unmute the computer", "turn the sound back on", "turn the sound on", "turn on the sound"], .unmute),
        (["pausa", "metti in pausa", "metti pausa", "ferma la riproduzione", "togli la musica", "spegni la musica", "pause", "stop playing", "stop playback"] + EnglishSpeech.each(["metti in pausa", "pausa", "ferma", "stoppa", "interrompi", "blocca"], playing)
            + EnglishSpeech.each(["pause", "stop"], thePlaying), .pause),
        (["togli la pausa", "togli dalla pausa", "unpause", "keep playing", "resume playing"] + EnglishSpeech.each(["riprendi", "fai ripartire", "rimetti", "riavvia"], ["la musica", "la canzone", "il brano", "la riproduzione", "la playlist"])
            + EnglishSpeech.each(["metti su", "mettimi su"], ["la musica", "un po di musica", "della musica"]) + EnglishSpeech.each(["accendi", "fai partire"], ["la musica"])
            + ["put some music on", "put the music on", "put on some music", "put on the music", "turn on the music", "turn the music on", "start the music"]
            + EnglishSpeech.each(["riprendi", "fai ripartire"], ["il video", "il film", "il podcast"]) + EnglishSpeech.each(["resume", "unpause"], thePlaying), .play),
        (EnglishSpeech.each(["", "la", "passa alla", "vai alla", "metti la", "salta alla"], ["prossima"], song) + EnglishSpeech.each(["", "la", "passa alla", "vai alla", "metti la"], song, ["successiva", "dopo"]) + EnglishSpeech.each(["", "il", "passa al", "vai al", "metti il", "salta al"], ["prossimo"], piece)
            + EnglishSpeech.each(["", "il", "passa al", "vai al", "metti il"], piece, ["successivo", "dopo"]) + EnglishSpeech.each(["salta", "salta la", "salta questa", "cambia"], song) + EnglishSpeech.each(["salta", "salta il", "salta questo", "cambia"], piece)
            + EnglishSpeech.each(["next", "the next", "go to the next", "play the next", "skip to the next", "skip", "skip the", "skip this", "skip that"], songs), .nextTrack),
        (EnglishSpeech.each(["", "la", "torna alla", "vai alla", "metti la", "rimetti la"], song, ["precedente", "di prima"]) + EnglishSpeech.each(["", "il", "torna al", "vai al", "metti il", "rimetti il"], piece, ["precedente", "di prima"])
            + EnglishSpeech.each(["previous", "the previous", "go to the previous", "go back to the previous", "play the previous", "go back to the last", "go back a", "go back one"], songs), .previousTrack),
    ])

    private static let askedFor = table([
        (["mettere in muto", "silenziare il mac", "togliere l audio", "disattivare l audio"], .mute), (["togliere il muto", "riattivare l audio", "rimettere l audio"], .unmute),
        (["mettere in pausa"] + EnglishSpeech.each(["mettere in pausa", "fermare", "stoppare", "interrompere"], playing), .pause), (EnglishSpeech.each(["riprendere", "far ripartire", "rimettere"], ["la musica", "la canzone", "il brano", "la riproduzione"]) + ["mettere su la musica", "mettere su un po di musica", "accendere la musica", "far partire la musica"], .play),
        (EnglishSpeech.each(["passare alla", "andare alla", "mettere la"], ["prossima"], song) + EnglishSpeech.each(["passare al", "andare al", "mettere il"], ["prossimo"], piece) + EnglishSpeech.each(["saltare questa", "saltare la", "cambiare"], song) + EnglishSpeech.each(["saltare questo", "saltare il"], piece), .nextTrack),
        (EnglishSpeech.each(["tornare alla", "rimettere la"], song, ["precedente", "di prima"]) + EnglishSpeech.each(["tornare al", "rimettere il"], piece, ["precedente", "di prima"]), .previousTrack),
    ])
    /// The one-word ones, kept by the open microphone.
    static let singleWords: Set<String> = ["muto", "silenzia", "pausa", "mute", "unmute", "pause", "unpause", "louder", "quieter"]
}
