import Testing
@testable import OnlySkyCore

@Suite("What the Mac answers by itself")
struct MacQuestionTests {
    @Test("Whole questions, in both languages", arguments: [
        ("Che ore sono?", .time), ("che ora è adesso", .time), ("OnlySky, sai che ore sono?", .time), ("Dimmi l'ora", .time), ("What time is it?", .time), ("what's the time", .time), ("Do you know what time it is?", .time),
        ("Che giorno è oggi?", .day), ("che giorno è", .day), ("Qual è la data di oggi?", .day), ("What day is it today?", .day), ("what's today's date", .day),
        ("Quanta batteria ho?", .battery), ("quanta batteria mi resta", .battery), ("A quanto è la batteria?", .battery), ("How much battery do I have left?", .battery), ("battery level", .battery),
        ("È in carica?", .charging), ("Il Mac è in carica?", .charging), ("Is my Mac charging?", .charging), ("is it plugged in?", .charging),
    ] as [(String, MacQuestion)])
    func asked(_ said: String, _ question: MacQuestion) { #expect(MacQuestion(said) == question) }

    @Test("Another place, another thing, another day: not the Mac's to say", arguments: [
        "Che ore sono a Tokyo?", "What time is it in Tokyo?", "Che ore sono e apri Safari", "A che ora è la riunione?", "Che giorno è Pasqua?", "Quanta batteria ha il telefono?", "Sta caricando?", "Is it loading?",
        "Che ora", "Ora", "La batteria", "Is Marco in charge?",
    ])
    func notAsked(_ said: String) { #expect(MacQuestion(said) == nil) }
}
