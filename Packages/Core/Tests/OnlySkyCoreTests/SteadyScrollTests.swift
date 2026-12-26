// A scroll that goes on by itself: what starts it, what changes it while it does, and how the other phrases about scrolling and pace stay
// what they were.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let grammar = InstantGrammar()

@Suite("A scroll that goes on")
struct SteadyScrollTests {
    @Test("starts, down unless said", arguments: [
        ("Continua a scorrere", ScrollDirection.down, SteadyScroll.usual), ("continua a scorrere giù", .down, SteadyScroll.usual), ("Continua a scorrere verso l'alto", .up, SteadyScroll.usual), ("Scorri lentamente", .down, SteadyScroll.slow),
        ("Scorri piano", .down, SteadyScroll.slow), ("Scorri giù lentamente", .down, SteadyScroll.slow), ("Scorri finché non ti fermo", .down, SteadyScroll.usual), ("Scorri da solo, per favore", .down, SteadyScroll.usual),
        ("Puoi continuare a scorrere?", .down, SteadyScroll.usual), ("Continua a scorrere velocemente", .down, SteadyScroll.fast), ("Scorri su piano piano", .up, SteadyScroll.slow),
        ("Keep scrolling", .down, SteadyScroll.usual), ("Keep scrolling up", .up, SteadyScroll.usual), ("Scroll slowly", .down, SteadyScroll.slow), ("Scroll down slowly", .down, SteadyScroll.slow), ("Scroll until I say stop", .down, SteadyScroll.usual),
        ("Could you keep scrolling?", .down, SteadyScroll.usual), ("Autoscroll", .down, SteadyScroll.usual), ("Continue scrolling down the page", .down, SteadyScroll.usual),
        ("Scroll by itself", .down, SteadyScroll.usual), ("Scroll the page by itself", .down, SteadyScroll.usual), ("Scroll up automatically", .up, SteadyScroll.usual), ("Scorri la pagina da sola", .down, SteadyScroll.usual),
        ("Scorri giù in automatico", .down, SteadyScroll.usual),
    ])
    func starts(_ utterance: String, _ direction: ScrollDirection, _ pace: Int) {
        let scroll = SteadyScroll(direction, pace: pace)
        #expect(SteadyScroll.start(utterance) == scroll)
        // No model.
        #expect(grammar.match(utterance) == [scroll.step])
        #expect(OpenMicFilter().judge(utterance, context: OpenMicContext(inConversation: true, ownerSpeaking: true)) == .command)
        #expect([.command, .likelyCommand].contains(OpenMicFilter().judge(utterance, context: OpenMicContext())))
    }

    @Test("one step, or something else", arguments: ["Scorri giù", "Scorri", "Scorri in fondo", "Scroll down", "Scroll to the top", "Continua", "Continua così", "Vai avanti", "Keep going", "Keep it", "Continua a parlare", "Scorri la lista e apri il terzo", "Parla piano", "Vai piano", ""])
    func single(_ utterance: String) {
        #expect(SteadyScroll.start(utterance) == nil)
    }

    @Test("changed while it goes on", arguments: [
        ("Più piano", SteadyScroll.Change.slower), ("Un po' più piano", .slower), ("Vai più piano", .slower), ("Rallenta", .slower), ("Troppo veloce", .slower), ("Più veloce", .faster), ("Vai più veloce", .faster), ("Scorri più velocemente", .faster), ("Accelera", .faster),
        ("Torna su", .turn(.up)), ("Su", .turn(.up)), ("Scorri giù", .turn(.down)),
        ("Slower", .slower), ("A bit slower", .slower), ("Slow down", .slower), ("Too fast", .slower), ("Faster", .faster), ("Go faster please", .faster), ("Speed up", .faster), ("Scroll back up", .turn(.up)), ("Down", .turn(.down)),
    ])
    func changes(_ utterance: String, _ change: SteadyScroll.Change) {
        #expect(SteadyScroll.change(utterance) == change)
        #expect(!grammar.isStop(utterance, whileRunning: true))
    }

    @Test("for somebody else, or another request", arguments: ["Apri Safari", "Vai a letto", "Più piano con quella radio", "Fermati", "Basta", "Stop", "Aspetta", "Clicca su Più", "Speak slower", "Slow down there, Tom", "Sul serio", "Continua a scorrere", ""])
    func unchanged(_ utterance: String) {
        #expect(SteadyScroll.change(utterance) == nil)
    }

    @Test("the pace has two ends")
    func bounds() {
        var scroll = SteadyScroll(.down)
        for _ in 0..<20 { scroll = scroll.changed(.slower) }
        #expect(scroll.pointsPerSecond == SteadyScroll.speeds.first)
        for _ in 0..<20 { scroll = scroll.changed(.faster) }
        #expect(scroll.pointsPerSecond == SteadyScroll.speeds.last)
        #expect(scroll.changed(.turn(.up)).direction == .up && scroll.changed(.turn(.up)).pointsPerSecond == scroll.pointsPerSecond)
    }
}
