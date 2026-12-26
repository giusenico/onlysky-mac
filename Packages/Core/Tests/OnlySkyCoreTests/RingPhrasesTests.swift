// What is said to a timer or a wake-up call that rings, or that has just rung. It is read only then.
import Testing
@testable import OnlySkyCore

@Suite("Words to something that rings")
struct RingPhrasesTests {
    @Test("It was heard, or it should be quiet", arguments: [
        "ok", "Ok, ok.", "Grazie!", "OnlySky, grazie", "va bene", "ho capito, grazie", "sono sveglio", "Sono sveglia, basta", "silenzio", "zitto", "smettila di suonare", "spegnila", "sì sì, mi alzo", "ok OnlySky",
        "thanks", "Okay, thank you", "got it", "I'm up", "im up", "I'm awake", "shut up", "turn it off", "stop ringing please", "all right, I'm getting up",
    ])
    func quiet(_ said: String) { #expect(RingPhrases.answer(said) != nil) }

    @Test("What people say to each other all the time, and what they do not", arguments: [
        ("ok", RingPhrases.Answer.everyday), ("Sì, va bene.", .everyday), ("ora arrivo", .everyday), ("ho capito, grazie", .everyday), ("OnlySky, grazie", .everyday), ("all right, now", .everyday), ("good, thanks", .everyday),
        ("ok, sono sveglio", .clear), ("adesso basta", .clear), ("ora mi alzo", .clear), ("silenzio", .clear), ("spegnila, grazie", .clear), ("okay, stop ringing", .clear), ("I'm up, thanks", .clear), ("that's enough", .clear),
    ])
    func whose(_ said: String, _ answer: RingPhrases.Answer) { #expect(RingPhrases.answer(said) == answer) }

    @Test("Anything else is not about it", arguments: [
        "", "ok, apri Safari", "grazie Marco, ci vediamo domani", "va bene la pasta", "spegni la luce", "sono sveglio da un'ora", "thanks for the update", "stop the music", "I'm up for it", "turn it off and open Mail",
    ])
    func others(_ said: String) { #expect(RingPhrases.answer(said) == nil) }

    @Test("Put off", arguments: [
        ("rimanda", 300), ("Rimanda di cinque minuti", 300), ("OnlySky, rimanda la sveglia di dieci minuti", 600), ("posticipa di un quarto d'ora", 900), ("rimandala di dieci", 600), ("altri dieci minuti", 600), ("Ancora cinque minuti!", 300),
        ("ok, altri cinque minuti per favore", 300), ("un altro minuto", 60), ("un'altra mezz'ora", 1_800), ("cinque minuti in più", 300), ("dammi altri dieci minuti", 600), ("fammi dormire ancora dieci minuti", 600),
        ("ricordamelo fra dieci minuti", 600), ("svegliami di nuovo fra un'ora e mezza", 5_400), ("più tardi", 300),
        ("snooze", 300), ("Snooze five minutes", 300), ("snooze for ten minutes please", 600), ("snooze it for half an hour", 1_800), ("snooze ten", 600), ("five more minutes", 300), ("another ten minutes", 600), ("another hour", 3_600), ("ten minutes more", 600),
        ("give me five more minutes", 300), ("remind me again in ten minutes", 600), ("remind me in ten minutes", 600), ("remind me later", 300), ("wake me up again in twenty minutes", 1_200),
    ])
    func putOff(_ said: String, _ seconds: Int) { #expect(RingPhrases.snooze(said)?.seconds == seconds) }

    @Test("Said of anything, unless it says of what or for how long", arguments: [
        ("più tardi", true), ("Non ora, grazie.", true), ("rimanda", true), ("not now", true), ("later", true), ("rimanda la sveglia", false), ("rimanda di cinque minuti", false), ("altri dieci minuti", false), ("snooze five minutes", false),
    ])
    func vague(_ said: String, _ isVague: Bool) { #expect(RingPhrases.snooze(said)?.isVague == isVague) }

    @Test("Not put off: something else, or not said for how long", arguments: [
        "", "dieci minuti", "ancora", "altri due", "rimanda la riunione con Marco", "rimanda indietro la mail", "svegliami fra dieci minuti", "avvisami fra dieci minuti", "ricordamelo", "ancora dieci minuti e poi usciamo",
        "aspetta dieci minuti", "ten minutes", "more", "remind me in ten minutes to call Anna", "wake me up in ten minutes", "snooze the meeting with Marco", "give me ten minutes",
    ])
    func notPutOff(_ said: String) { #expect(RingPhrases.snooze(said) == nil) }
}
