// OnlySkyCore — websites that people open by name as they open an app («apri YouTube», «vai su Gmail», "go to Wikipedia"), and the tabs
// of a browser by their number.
//
// A fixed list, by exact name: an address is never guessed. The grammar only says `open "YouTube"`: an app of that name, if the Mac has
// one, is what opens. The session looks here when none answers.
import OnlySkyContract

public enum KnownSites {
    /// The address of the site that `name` stands for, as it is typed in a browser's bar.
    public static func address(of name: String) -> String? {
        sites[TextNormalizer.normalize(name)].map { tr($0.italian, $0.english) }
    }

    /// `spoken` (normalised) as the site writes its own name.
    static func name(_ spoken: String) -> String? { sites[spoken]?.name }

    private struct Site {
        let name, italian, english: String
        init(_ name: String, _ italian: String, _ english: String? = nil) {
            (self.name, self.italian, self.english) = (name, italian, english ?? italian)
        }
    }

    private static let sites: [String: Site] = [
        "google": Site("Google", "google.com"), "youtube": Site("YouTube", "youtube.com"), "you tube": Site("YouTube", "youtube.com"), "gmail": Site("Gmail", "mail.google.com"),
        "google maps": Site("Google Maps", "maps.google.com"), "google drive": Site("Google Drive", "drive.google.com"), "google docs": Site("Google Docs", "docs.google.com"),
        "google documenti": Site("Google Docs", "docs.google.com"), "google calendar": Site("Google Calendar", "calendar.google.com"), "google translate": Site("Google Translate", "translate.google.com"),
        "google traduttore": Site("Google Translate", "translate.google.com"), "google news": Site("Google News", "news.google.com"), "google meet": Site("Google Meet", "meet.google.com"),
        // The owner's language says which shop and which encyclopaedia.
        "amazon": Site("Amazon", "amazon.it", "amazon.com"), "ebay": Site("eBay", "ebay.it", "ebay.com"), "wikipedia": Site("Wikipedia", "it.wikipedia.org", "en.wikipedia.org"),
        "facebook": Site("Facebook", "facebook.com"), "instagram": Site("Instagram", "instagram.com"), "twitter": Site("Twitter", "x.com"), "reddit": Site("Reddit", "reddit.com"),
        "tiktok": Site("TikTok", "tiktok.com"), "linkedin": Site("LinkedIn", "linkedin.com"), "github": Site("GitHub", "github.com"), "netflix": Site("Netflix", "netflix.com"), "booking": Site("Booking", "booking.com"),
        // Apps for most people, sites for those who never installed them.
        "whatsapp": Site("WhatsApp", "web.whatsapp.com"), "whatsapp web": Site("WhatsApp Web", "web.whatsapp.com"), "chatgpt": Site("ChatGPT", "chatgpt.com"), "claude": Site("Claude", "claude.ai"),
        "spotify": Site("Spotify", "open.spotify.com"),
    ]

    /// «Vai su YouTube»: what stands before the name, plain and after «puoi».
    static let goVerbs = OpenMicTables.longestFirst(["vai su", "andiamo su", "torna su", "portami su", "vai sul sito di", "vai al sito di", "apri il sito di", "aprimi il sito di", "portami sul sito di"])
    static let goAfterModal = OpenMicTables.longestFirst(["andare su", "tornare su", "portarmi su", "andare sul sito di", "aprire il sito di", "aprirmi il sito di"])
    /// "The YouTube website".
    static let siteNouns: Set<String> = ["website", "site"]
}

extension InstantGrammar {
    /// ⌘1 to ⌘8 for «vai alla terza scheda», "switch to tab 3". Only a browser has these: the caller knows what is in front. The last tab
    /// is not one of them (⌘9 is not the last one everywhere).
    public func numberedTab(_ utterance: String) -> Action? {
        func tab(_ words: [String]) -> Action? {
            Self.tabNumbers[words.joined(separator: " ")].map { .key(KeyChord(modifiers: [.cmd], key: String($0))) }
        }
        if let action = tab(Self.stripFillers(TextNormalizer.words(utterance))) ?? tab(TextNormalizer.words(EnglishRequest(utterance).text)) { return action }
        var cursor = UtteranceCursor(utterance)
        _ = cursor.takeOpening()
        return tab(TextNormalizer.words(cursor.rest(without: EverydayTables.fillers)))
    }

    private static let tabNumbers: [String: Int] = {
        let italian: [(feminine: String, masculine: String, count: String)] = [
            ("prima", "primo", "uno"), ("seconda", "secondo", "due"), ("terza", "terzo", "tre"), ("quarta", "quarto", "quattro"), ("quinta", "quinto", "cinque"), ("sesta", "sesto", "sei"),
            ("settima", "settimo", "sette"), ("ottava", "ottavo", "otto"),
        ]
        let english: [(ordinal: String, short: String, count: String)] = [
            ("first", "1st", "one"), ("second", "2nd", "two"), ("third", "3rd", "three"), ("fourth", "4th", "four"), ("fifth", "5th", "five"), ("sixth", "6th", "six"), ("seventh", "7th", "seven"), ("eighth", "8th", "eight"),
        ]
        let toThe = ["", "la", "vai alla", "vai sulla", "passa alla", "torna alla", "apri la", "mostra la", "mostrami la", "andare alla", "passare alla", "tornare alla", "aprire la"]
        let to = ["", "il", "vai al", "passa al", "torna al", "apri il", "andare al", "passare al"]
        let go = ["", "go to", "switch to", "jump to", "move to", "go back to", "switch back to", "open", "show", "show me", "take me to"]
        var numbers: [String: Int] = [:]
        for index in italian.indices {
            let (it, en, number) = (italian[index], english[index], index + 1)
            let phrases = EnglishSpeech.each(toThe, [it.feminine], ["scheda", "tab"]) + EnglishSpeech.each(to, [it.masculine], ["tab"])
                + EnglishSpeech.each(["", "vai alla", "passa alla", "torna alla", "andare alla", "passare alla"], ["scheda"], ["", "numero"], [it.count, "\(number)"])
                + EnglishSpeech.each(go, ["", "the"], [en.ordinal, en.short], ["tab"]) + EnglishSpeech.each(go, ["tab"], ["", "number"], [en.count, "\(number)"])
            for phrase in phrases { numbers[phrase] = number }
        }
        return numbers
    }()
}
