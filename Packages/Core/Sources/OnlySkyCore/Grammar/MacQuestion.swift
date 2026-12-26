// OnlySkyCore — «che ore sono?», «quanta batteria ho?»: what the Mac knows by itself, and answers with no model.
//
// Only the whole sentence: «che ore sono a Tokyo?» and «quanta batteria ha il telefono?» are other questions. «Sta caricando?» is not here:
// a page does that too.

public enum MacQuestion: Equatable, Sendable {
    case time, day, battery, charging

    public init?(_ utterance: String) {
        let words = TextNormalizer.words(utterance)
        guard !words.isEmpty, words.count <= Self.longest else { return nil }
        // Courtesy also takes «che» and «ora» away, which are half of some of these.
        guard let question = Self.phrases[words.joined(separator: " ")] ?? Self.phrases[BoardPhrases.withoutCourtesy(words).joined(separator: " ")] else { return nil }
        self = question
    }

    private static let longest = 14

    private static let phrases: [String: MacQuestion] = {
        let asks = ["", "sai", "sai dirmi", "mi dici", "mi sai dire", "dimmi", "puoi dirmi"]
        let asksInEnglish = ["", "tell me", "do you know", "can you tell me"]
        var table: [String: MacQuestion] = [:]
        func add(_ question: MacQuestion, _ phrases: [String]) {
            for phrase in phrases { table[TextNormalizer.words(phrase).joined(separator: " ")] = question }
        }
        add(.time, EnglishSpeech.each(asks, ["che ore sono", "che ora è", "l'ora", "che ore sono adesso", "che ora è adesso", "che ore sono ora"]))
        add(.time, EnglishSpeech.each(asksInEnglish, ["what time is it", "what time it is", "the time", "what the time is", "what time is it now", "what time is it right now"]))
        add(.time, ["what's the time", "what is the time", "what's the time now", "l'ora esatta", "dimmi l'ora esatta"])
        add(.day, EnglishSpeech.each(asks, ["che giorno è", "che giorno è oggi", "che giorno della settimana è", "che giorno della settimana è oggi", "che data è oggi", "la data di oggi", "quanti ne abbiamo oggi", "oggi che giorno è"]))
        add(.day, ["qual è la data di oggi", "qual è la data oggi"])
        add(.day, EnglishSpeech.each(asksInEnglish, ["what day is it", "what day it is", "what day is it today", "what day it is today", "what day is today", "today's date", "what day of the week is it", "what the date is"]))
        add(.day, ["what's the date", "what is the date", "what's the date today", "what is the date today", "what's today's date", "what is today's date", "what date is it", "what date is it today"])
        let mac = ["il mac", "questo mac", "il computer", "il mio mac"]
        add(.battery, EnglishSpeech.each(asks, ["quanta batteria ho", "quanta batteria ho ancora", "quanta batteria mi resta", "quanta batteria mi rimane", "quanta batteria resta", "quanta batteria rimane", "quanta batteria c'è", "quanta batteria abbiamo", "a quanto è la batteria", "a che punto è la batteria", "quanto è carica la batteria", "il livello della batteria"]))
        add(.battery, EnglishSpeech.each(["quanta batteria ha", "quanto è carico"], mac))
        add(.battery, ["livello della batteria", "livello batteria", "percentuale della batteria", "percentuale batteria", "qual è il livello della batteria", "come sta la batteria", "com'è messa la batteria"])
        add(.battery, EnglishSpeech.each(asksInEnglish, ["how much battery do I have", "how much battery do I have left", "how much battery I have", "how much battery I have left", "how much battery is left", "how much battery is there", "how much battery have I got", "how much battery does my Mac have", "how much battery does the Mac have", "the battery level"]))
        add(.battery, ["battery level", "battery percentage", "what's my battery", "what's my battery level", "what's the battery level", "what is my battery level", "what is the battery level", "what's the battery at", "what's my battery at", "how's my battery", "how's the battery"])
        add(.charging, ["è in carica", "sei in carica", "è attaccato alla corrente", "è collegato alla corrente", "la batteria è in carica", "la batteria sta caricando", "la batteria si sta caricando"])
        add(.charging, EnglishSpeech.each(mac, ["è in carica", "sta caricando", "si sta caricando", "è attaccato alla corrente", "è collegato alla corrente"]))
        add(.charging, EnglishSpeech.each(["è in carica", "sta caricando", "si sta caricando"], ["il mac", "questo mac", "il computer", "la batteria"]))
        add(.charging, ["is it plugged in", "am I plugged in", "are you charging"])
        add(.charging, EnglishSpeech.each(["is"], ["my mac", "the mac", "this mac", "my computer", "the computer", "the battery", "my battery"], ["charging", "plugged in"]))
        return table
    }()
}
