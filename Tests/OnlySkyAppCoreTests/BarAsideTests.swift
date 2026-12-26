// Kit's `aside(text, done:)`, a reply given beside the running task (chat, or the planner's
// tell_user). The bar shows it at once, under what the task is doing, and it has its own time: it outlives the
// end of the task, it is not lost to the task's own final reply, and the owner's stops take it away.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@MainActor
private final class AsideRig {
    let scheduler = ManualScheduler()
    lazy var model = BarModel(scheduler: scheduler)
    var announced: [String] = []

    init(mode: ExecutionMode = .act) {
        model.mode = mode
        model.onAnnounce = { [unowned self] in announced.append($0) }
    }

    var content: BarContent? { model.display?.content }
    /// The asides drawn under the task's lines, oldest first.
    var asides: [String] { content?.asides.map(\.text) ?? [] }

    func apply(_ events: SessionEvent...) { events.forEach(model.apply) }

    /// A planner run in Azione, between two actions: Kit keeps `.acting` for the whole run.
    func startTask() {
        apply(.heard("prenota il volo"), .state(.thinking), .routed(.planner), .state(.acting),
              .willPerform(.open(app: "Safari"), frame: nil), .performed(.open(app: "Safari"), .ok))
    }
}

private let answer = "Domani a Roma ci sono 14 gradi e un po' di pioggia."

@Suite("Bar: a reply beside the running task")
@MainActor
struct BarAsideTests {
    @Test("Shown at once under the task's own lines, which stay; the whole text each time")
    func besideTheTask() {
        let rig = AsideRig()
        rig.startTask()
        #expect(rig.content == .working(listening: false))   // Azione, acting: the pill as before
        rig.apply(.aside("Domani a", done: false))
        #expect(rig.content?.utterance == "«prenota il volo»")
        #expect(rig.content?.actionLine == "Apro Safari")
        #expect(rig.content?.mark == .acting)
        #expect(rig.content?.asides == [BarAsideLine(text: "Domani a", isWriting: true)])
        rig.apply(.aside(answer, done: false))
        #expect(rig.content?.asides == [BarAsideLine(text: answer, isWriting: true)])
        rig.apply(.aside(answer, done: true))
        #expect(rig.content?.asides == [BarAsideLine(text: answer, isWriting: false)])
        // The task goes on beside it.
        rig.apply(.willPerform(.scroll(.down, amount: 3), frame: nil))
        #expect(rig.content?.actionLine == "Scorro giù")
        #expect(rig.asides == [answer])
    }

    @Test("Its time once done: 2.5 s + 55 ms a character, at least 4 s, like any reply; then the bar is as it was")
    func time() {
        #expect(BarModel.readingTime(for: "Sì.") == 4)
        #expect(abs(BarModel.readingTime(for: String(repeating: "a", count: 100)) - 8) < 0.000_001)
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside(answer, done: false))
        rig.scheduler.advance(by: 5)
        rig.apply(.aside(answer, done: true))                // its time starts now
        rig.scheduler.advance(by: BarModel.readingTime(for: answer) - 0.01)
        #expect(rig.asides == [answer])
        rig.scheduler.advance(by: 0.01)
        #expect(rig.model.state.aside == nil)
        #expect(rig.content == .working(listening: false))   // acting again, nothing to read
        #expect(rig.scheduler.pendingCount == 0)
    }

    @Test("A question asked beside the task: marked as one, it stays while the task goes on and ends, until it is answered")
    func question() {
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside("Parto da Milano o da", done: false))
        #expect(rig.content?.asides.first?.isQuestion == false)
        rig.apply(.aside("Parto da Milano o da Roma?", done: true))
        #expect(rig.content?.asides == [BarAsideLine(text: "Parto da Milano o da Roma?", isQuestion: true)])
        rig.scheduler.advance(by: 600)
        rig.apply(.willPerform(.scroll(.down, amount: 3), frame: nil))
        #expect(rig.asides == ["Parto da Milano o da Roma?"])
        rig.apply(.instructionQueued("da Roma"))
        #expect(rig.asides.isEmpty && rig.content?.text == "Aggiunto: «da Roma»")

        rig.apply(.aside("E il ritorno?", done: true), .finished(Sample.record), .state(.idle))
        rig.scheduler.advance(by: 600)
        #expect(rig.content == BarContent(mark: .question, text: "E il ritorno?"))
        // Something else asked for, however soon.
        rig.apply(.heard("apri Mail"))
        #expect(rig.asides.isEmpty && rig.content?.text == nil)
        rig.apply(.aside("Quale casella?", done: true), .heard("quella di lavoro"))
        #expect(rig.asides.isEmpty)
    }

    @Test("Esc closes a question like any reply")
    func questionEscaped() {
        let rig = AsideRig()
        rig.apply(.aside("E il ritorno?", done: true), .escapePressed)
        #expect(rig.content == nil)
    }

    @Test("The task's events do not restart or cut its time")
    func ownTime() {
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside(answer, done: true))
        rig.scheduler.advance(by: 3)
        rig.apply(.willPerform(.scroll(.down, amount: 3), frame: nil), .performed(.scroll(.down, amount: 3), .ok),
                  .replyPartial("Cerco il volo"), .replyPartial(""), .instructionQueued("di mattina"))
        rig.scheduler.advance(by: BarModel.readingTime(for: answer) - 3 - 0.01)
        #expect(rig.asides == [answer])
        rig.scheduler.advance(by: 0.01)
        #expect(rig.asides.isEmpty)
    }

    @Test("«» with done: the unfinished one goes; a finished one is not touched")
    func withdrawn() {
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside("Domani a", done: false), .aside("", done: true))
        #expect(rig.model.state.aside == nil)
        #expect(rig.content == .working(listening: false))
        rig.apply(.aside(answer, done: true), .aside("", done: true))
        #expect(rig.asides == [answer])
        #expect(rig.announced == [answer])
    }

    @Test("An unfinished one with no news for 15 s goes (its end never came)")
    func stalled() {
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside("Domani", done: false))
        rig.scheduler.advance(by: 14)
        rig.apply(.aside("Domani a", done: false))
        rig.scheduler.advance(by: 14.9)
        #expect(rig.asides == ["Domani a"])
        rig.scheduler.advance(by: 0.1)
        #expect(rig.asides.isEmpty)
    }

    @Test("A newer one takes its place; one finished less than 2 s ago stays above it until its 2 s are up")
    func newer() {
        #expect(BarModel.asideProtectedTime == 2)
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside("Primo.", done: true))
        rig.scheduler.advance(by: 1)
        rig.apply(.aside("Secondo", done: false))
        #expect(rig.content?.asides == [BarAsideLine(text: "Primo.", isWriting: false), BarAsideLine(text: "Secondo", isWriting: true)])
        rig.apply(.aside("Secondo, lungo", done: false))
        #expect(rig.asides == ["Primo.", "Secondo, lungo"])
        rig.scheduler.advance(by: 1)
        #expect(rig.asides == ["Secondo, lungo"])
        rig.apply(.aside("Secondo, lungo.", done: true))
        rig.scheduler.advance(by: 2)
        rig.apply(.aside("Terzo.", done: true))              // the second had its 2 s
        #expect(rig.asides == ["Terzo."])
        #expect(rig.announced == ["Primo.", "Secondo, lungo.", "Terzo."])
    }

    @Test("tell_user in the middle of a chat reply being written: neither is lost, and withdrawing the chat keeps it")
    func interleaved() {
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside("La capitale", done: false), .aside("Ho trovato tre voli.", done: true), .aside("La capitale è", done: false))
        #expect(rig.asides == ["Ho trovato tre voli.", "La capitale è"])
        rig.apply(.aside("", done: true))
        #expect(rig.asides == ["Ho trovato tre voli."])
        rig.scheduler.advance(by: BarModel.readingTime(for: "Ho trovato tre voli.") - 0.01)
        #expect(rig.asides == ["Ho trovato tre voli."])
        rig.scheduler.advance(by: 0.01)
        #expect(rig.asides.isEmpty)
    }

    @Test("Cleaned like a reply: no hidden characters, line breaks kept, at most 4000 characters")
    func cleaned() {
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside("Uno\u{202E}\n\n\n\nDue\n", done: true))
        #expect(rig.asides == ["Uno\n\nDue"])
        rig.apply(.aside(" \u{202E}\n", done: false))
        #expect(rig.asides == ["Uno\n\nDue"])
        rig.scheduler.advance(by: 2)
        rig.apply(.aside(String(repeating: "a", count: 5000), done: true))
        #expect(rig.asides.first?.count == BarModel.maxStoredCharacters + 1)
    }

    @Test("VoiceOver: once, when done; the menu's «Ultima risposta» has the whole text")
    func announced() {
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside("Domani a", done: false), .aside(answer, done: false))
        #expect(rig.announced.isEmpty)
        #expect(rig.model.lastReply == nil)
        rig.apply(.aside(answer, done: true))
        #expect(rig.announced == [answer])
        #expect(rig.model.lastReply == answer)
        // The same words again, or the task ending with them: not read twice.
        rig.apply(.aside(answer, done: true), .spoke(answer))
        #expect(rig.announced == [answer])
    }

    @Test("In Guida it shows under «Farei: …», and stays through «Tocca a te»")
    func guida() {
        let rig = AsideRig(mode: .dryRun)
        rig.apply(.heard("premi invia"), .state(.thinking), .state(.acting), .willPerform(.press(4), frame: Sample.frame), .aside(answer, done: true))
        #expect(rig.content?.actionLine == "Farei: clic")
        #expect(rig.asides == [answer])
        rig.apply(.guidancePoint(point: CGPoint(x: 10, y: 10), note: "Premi qui"), .guidanceWaiting(true))
        #expect(rig.content?.mark == .yourTurn)
        #expect(rig.asides == [answer])
    }

    @Test("Ignored speech does not show while one is up")
    func ignoredSpeech() {
        let rig = AsideRig()
        rig.apply(.state(.idle), .aside(answer, done: true), .ignoredSpeech("bla"))
        #expect(rig.model.state.message == nil)
    }
}

@Suite("Bar: an aside and the end of the task")
@MainActor
struct BarAsideEndTests {
    @Test("The task ends without a reply: the aside keeps its time, alone as the bar's text once the task's lines are gone")
    func outlivesTheTask() {
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside(answer, done: true), .finished(Sample.record), .state(.idle))
        #expect(rig.asides == [answer])
        rig.scheduler.advance(by: BarModel.lingerSeconds)
        #expect(rig.content == BarContent(mark: .reply, text: answer))
        rig.scheduler.advance(by: BarModel.readingTime(for: answer) - BarModel.lingerSeconds - 0.01)
        #expect(rig.content?.text == answer)
        rig.scheduler.advance(by: 0.01)
        #expect(rig.model.display == nil)
        #expect(rig.scheduler.pendingCount == 0)
    }

    @Test("The task's final reply takes the main place; the aside stays under it for its own time")
    func finalReply() {
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside(answer, done: true))
        rig.scheduler.advance(by: 1)
        rig.apply(.spoke("Volo prenotato."), .finished(Sample.record), .state(.idle))
        #expect(rig.content?.text == "Volo prenotato.")
        #expect(rig.content?.mark == .reply)
        #expect(rig.asides == [answer])
        rig.scheduler.advance(by: BarModel.minReadingTime)   // the short final reply has gone
        #expect(rig.content == BarContent(mark: .reply, text: answer))
        rig.scheduler.advance(by: BarModel.readingTime(for: answer) - BarModel.minReadingTime - 1)
        #expect(rig.model.display == nil)
        #expect(rig.announced == [answer, "Volo prenotato."])
        #expect(rig.model.lastReply == "Volo prenotato.")
    }

    @Test("A final reply that repeats it word for word shows once")
    func sameText() {
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside("Volo prenotato.", done: true), .spoke("Volo prenotato."), .state(.idle))
        #expect(rig.content?.text == "Volo prenotato.")
        #expect(rig.asides.isEmpty)
        #expect(rig.model.state.aside == nil)
    }

    @Test("A question at the end stays; the aside under it goes at its time")
    func question() {
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside(answer, done: true), .spoke("Prenoto quello delle 9?"), .state(.idle))
        rig.scheduler.advance(by: 60)
        #expect(rig.content?.mark == .question)
        #expect(rig.asides.isEmpty)
    }

    @Test("A warning at the end («Sospeso: …») keeps it")
    func takeover() {
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside(answer, done: true), .skipped("Sospeso: hai usato il mouse"), .finished(Sample.record), .state(.idle))
        #expect(rig.content?.mark == .warning)
        #expect(rig.asides == [answer])
    }

    @Test("Continuous listening: the pill comes back after it, not before; a sentence forming pauses its time")
    func pill() {
        let rig = AsideRig()
        rig.model.continuousListening = true
        rig.startTask()
        rig.apply(.aside(answer, done: true), .state(.idle))
        rig.scheduler.advance(by: BarModel.lingerSeconds)
        #expect(rig.content?.text == answer)
        rig.apply(.partial("e dopodomani"))
        #expect(rig.content?.mark == .listening)
        #expect(rig.content?.text == "e dopodomani")
        #expect(rig.asides == [answer])
        rig.scheduler.advance(by: 60)
        #expect(rig.asides == [answer])
        rig.apply(.partial(""))
        #expect(rig.content?.text == answer)
        rig.scheduler.advance(by: BarModel.readingTime(for: answer))
        #expect(rig.content == .resting)
    }
}

@Suite("Bar: what takes an aside away")
@MainActor
struct BarAsideStopTests {
    @Test("The owner stops everything: Esc, «ferma», the menu's «Ferma tutto»: gone at once, just finished or not")
    func stops() {
        for done in [false, true] {
            for stop in 0..<3 {
                let rig = AsideRig()
                rig.startTask()
                rig.apply(.aside("Primo.", done: true), .aside(answer, done: done))
                switch stop {
                case 0: rig.apply(.escapePressed)
                case 1: rig.apply(.routed(.stop))
                default: rig.model.ownerStopped()
                }
                #expect(rig.model.state.aside == nil, "\(done) \(stop)")
                #expect(rig.model.state.earlierAside == nil, "\(done) \(stop)")
                rig.apply(.spoke("Interrotto: ho fermato tutto."), .finished(Sample.record), .state(.idle))
                #expect(rig.asides.isEmpty)
                #expect(rig.content?.text == "Interrotto: ho fermato tutto.")
            }
        }
    }

    @Test("«Ferma tutto» with nothing beside the task changes nothing else")
    func ownerStoppedAlone() {
        let rig = AsideRig()
        rig.apply(.heard("cerca"), .state(.thinking))
        let before = rig.model.state
        rig.model.ownerStopped()
        #expect(rig.model.state == before)
    }

    @Test("The talk key: gone at once, the bar is for the new sentence")
    func talkKey() {
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside(answer, done: true), .state(.listening))
        #expect(rig.content == BarContent(mark: .listening, text: "Ti ascolto…", emphasis: .quiet))
    }

    @Test("A new command: gone, unless it was finished less than 2 s ago: then it keeps its time")
    func newCommand() {
        let read = AsideRig()
        read.startTask()
        read.apply(.aside(answer, done: true))
        read.scheduler.advance(by: 2)
        read.apply(.heard("apri Mail"))
        #expect(read.model.state.aside == nil)

        let writing = AsideRig()
        writing.startTask()
        writing.apply(.aside("Domani a", done: false), .heard("apri Mail"))
        #expect(writing.model.state.aside == nil)

        let fresh = AsideRig()
        fresh.startTask()
        fresh.apply(.aside(answer, done: true))
        fresh.scheduler.advance(by: 1)
        fresh.apply(.heard("apri Mail"), .state(.thinking))
        #expect(fresh.content?.utterance == "«apri Mail»")
        #expect(fresh.asides == [answer])
        fresh.scheduler.advance(by: BarModel.readingTime(for: answer) - 1)
        #expect(fresh.asides.isEmpty)
    }

    @Test("Another session: the unfinished one goes (nothing more of it arrives), a finished one keeps its time")
    func rebuilt() {
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside("Domani a", done: false))
        rig.model.sessionReplaced()
        #expect(rig.model.state.aside == nil)
        rig.apply(.aside(answer, done: true))
        rig.model.sessionReplaced()
        rig.scheduler.advance(by: BarModel.lingerSeconds)
        #expect(rig.content?.text == answer)
    }
}

@Suite("Bar: an aside never brings the bar over a click target")
@MainActor
struct BarAsideSafetyTests {
    private let point = CGPoint(x: 720, y: 850)
    private var box: CGRect { OverlayClearance.boxes(for: [point])[0] }

    @Test("Azione, acting with an aside up: aside from the target and the cleared squares until that action's outcome")
    func inFlight() {
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside(answer, done: true))
        rig.apply(.actionTarget(label: "Invia", role: "AXButton"), .willPerform(.press(4), frame: Sample.frame))
        rig.model.clear(boxes: [box])
        #expect(rig.model.display?.keepOut == [Sample.frame, box])
        // Not this action's outcome: a line from another job (listening off, the voice, another action's end).
        for event: SessionEvent in [.skipped("Ascolto spento"), .failed("microfono occupato"), .state(.acting), .aside(answer, done: true),
                                    .replyPartial("Premo"), .performed(.wait(ms: 10), .ok), .instructionQueued("x"), .continuousListening(.off)] {
            rig.apply(event)
            #expect(rig.model.display?.keepOut.contains(Sample.frame) == true, "\(event)")
            #expect(rig.model.display?.keepOut.contains(box) == true, "\(event)")
        }
        rig.apply(.performed(.press(4), .ok))
        #expect(rig.model.display?.keepOut == [])
    }

    @Test("Every end of the action releases them: performed, denied, the turn's end, another session")
    func released() {
        for end: SessionEvent in [.performed(.press(4), .staleTarget), .denied(.press(4), "no"), .finished(Sample.record)] {
            let rig = AsideRig()
            rig.startTask()
            rig.apply(.aside(answer, done: true), .willPerform(.press(4), frame: Sample.frame))
            rig.model.clear(boxes: [box])
            rig.apply(end)
            #expect(rig.model.display?.keepOut == [], "\(end)")
        }
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside(answer, done: true), .willPerform(.press(4), frame: Sample.frame))
        rig.model.sessionReplaced()
        #expect(rig.model.display?.keepOut == [])
    }

    @Test("The aside gone while acting: the pill again at once")
    func offAgain() {
        let rig = AsideRig()
        rig.startTask()
        rig.apply(.aside("Domani", done: false))
        #expect(rig.model.display != nil)
        rig.apply(.aside("", done: true))
        #expect(rig.content == .working(listening: false))
    }
}
