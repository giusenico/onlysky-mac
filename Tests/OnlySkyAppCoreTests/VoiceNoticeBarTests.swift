// Kit's `voiceNotice`, a line about whose voice is listened to. It has a place of its own on the bar, under whatever
// is there: it never hides the approval's line nor what a running turn is doing, never cuts a reply, and waits when there is
// no room. That the switch went off by itself is never lost.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@MainActor
private final class NoticeRig {
    let scheduler = ManualScheduler()
    lazy var model = BarModel(scheduler: scheduler)
    var announced: [String] = []

    init(mode: ExecutionMode = .dryRun) {
        model.mode = mode
        model.onAnnounce = { [unowned self] in announced.append($0) }
    }

    var content: BarContent? { model.display?.content }
    var text: String? { content?.text }
    /// Everything the bar says besides the turn's own lines.
    var beside: [String] { content?.asides.map(\.text) ?? [] }

    func apply(_ events: SessionEvent...) { events.forEach(model.apply) }
}

private let refused = "Non sono sicuro che sia tu: ripeti con una frase più lunga, oppure usa il tasto per parlare."
private let gone = "Non riesco più a riconoscere la tua voce: da ora ascolto tutti. Si rimedia in Impostazioni › Voce."

private func voice(onlyOwner: Bool) -> SessionEvent {
    .voiceState(OwnerVoiceState(isModelOnDisk: true, isVoiceLearned: true, onlyOwner: onlyOwner))
}

@Suite("Bar: a line about whose voice is listened to")
@MainActor
struct VoiceNoticeBarTests {
    @Test("At rest: said calmly, whole, for its reading time; then the pill is back")
    func atRest() {
        let rig = NoticeRig()
        rig.model.continuousListening = true
        rig.apply(.voiceNotice(refused))
        #expect(rig.content == BarContent(mark: .reply, text: refused))
        rig.scheduler.advance(by: BarModel.readingTime(for: refused) - 0.01)
        #expect(rig.text == refused)
        rig.scheduler.advance(by: 0.01)
        #expect(rig.content == .resting)
        #expect(rig.scheduler.pendingCount == 0)
    }

    @Test("Not a reply: neither in the menu nor read out by VoiceOver")
    func notAReply() {
        let rig = NoticeRig()
        rig.apply(.voiceNotice(refused))
        #expect(rig.model.lastReply == nil)
        #expect(rig.announced.isEmpty)
    }

    @Test("A newer one takes its place, and it takes the place of an ignored sentence")
    func newest() {
        let rig = NoticeRig()
        rig.apply(.ignoredSpeech("«accendi la luce» — non è una richiesta"), .voiceNotice(refused))
        #expect(rig.content == BarContent(mark: .reply, text: refused))
        rig.apply(.voiceNotice("Da ora ascolto solo te."))
        #expect(rig.content == BarContent(mark: .reply, text: "Da ora ascolto solo te."))
    }

    @Test("While a turn runs its own lines stay, the notice is under them")
    func besideATurn() {
        let rig = NoticeRig()
        rig.apply(.heard("prenota il volo"), .state(.thinking), .voiceNotice(refused))
        #expect(rig.content?.utterance == "«prenota il volo»")
        #expect(rig.text == BarReducer.thinkingText)
        #expect(rig.content?.mark == .thinking)
        #expect(rig.beside == [refused])
        rig.apply(.state(.background))
        #expect(rig.text == BarReducer.backgroundText)
        #expect(rig.beside == [refused])
    }

    @Test("«Tocca a te» stays whole above it")
    func besideTheOwnersTurn() {
        let rig = NoticeRig()
        rig.apply(.heard("come cambio lo sfondo?"), .state(.acting), .spoke("Apri le impostazioni."), .guidanceWaiting(true), .voiceNotice(refused))
        #expect(rig.content?.mark == .yourTurn)
        #expect(rig.text == "Apri le impostazioni.")
        #expect(rig.beside == [refused])
        #expect(rig.content.map(BarLayout.isStrip) == false)
    }

    @Test("A reply being read is not cut nor shortened: same text, same time")
    func reply() {
        let reply = "Domani a Roma ci sono 14 gradi e un po' di pioggia."
        let rig = NoticeRig()
        rig.apply(.heard("che tempo fa?"), .state(.idle), .spoke(reply))
        rig.scheduler.advance(by: 1)
        rig.apply(.voiceNotice(refused))
        #expect(rig.text == reply)
        #expect(rig.beside == [refused])
        #expect(rig.content.map(BarLayout.isStrip) == false)
        rig.scheduler.advance(by: BarModel.readingTime(for: reply) - 1 - 0.01)
        #expect(rig.text == reply)
        rig.scheduler.advance(by: 0.01)
        #expect(rig.content == BarContent(mark: .reply, text: refused))
        #expect(rig.model.lastReply == reply)
    }

    @Test("A question keeps waiting for its answer")
    func question() {
        let rig = NoticeRig()
        rig.apply(.spoke("Quale Marco: Rossi o Bianchi?"), .voiceNotice(refused))
        #expect(rig.content?.isQuestion == true)
        rig.scheduler.advance(by: 60)
        #expect(rig.content == BarContent(mark: .question, text: "Quale Marco: Rossi o Bianchi?"))
    }

    @Test("Never with the approval panel up: it waits, and shows once that is over")
    func approval() {
        let rig = NoticeRig()
        rig.apply(.heard("invia la mail"), .state(.awaitingConfirmation), .voiceNotice(refused))
        #expect(rig.text == BarReducer.awaitingText)
        #expect(rig.beside.isEmpty)
        rig.scheduler.advance(by: 5)
        rig.apply(.state(.thinking))
        #expect(rig.beside == [refused])
    }

    @Test("A sentence being heard, a reply being written, a reply beside the task: it waits for its place", arguments: [
        ([SessionEvent.state(.listening), .partial("apri le")], [SessionEvent.state(.idle)]),
        ([.partial("apri le impostazioni")], [.partial("")]),
        ([.heard("che tempo fa?"), .state(.thinking), .replyPartial("Domani a")], [.replyPartial("")]),
        ([.heard("prenota il volo"), .state(.thinking), .aside("Domani a", done: false)], [.aside("", done: true)]),
    ])
    func waits(busy: [SessionEvent], over: [SessionEvent]) {
        let rig = NoticeRig()
        busy.forEach(rig.model.apply)
        let before = rig.content
        rig.apply(.voiceNotice(refused))
        #expect(rig.content == before)
        over.forEach(rig.model.apply)
        #expect(rig.beside == [refused] || rig.text == refused)
    }

    @Test("In Azione, while OnlySky acts, it never opens the pill; it shows when the bar is back")
    func acting() {
        let rig = NoticeRig(mode: .act)
        rig.apply(.heard("prenota il volo"), .state(.thinking), .state(.acting), .voiceNotice(refused))
        #expect(rig.content == .working(listening: false))
        rig.apply(.state(.thinking))
        #expect(rig.beside == [refused])
        // Up already when it starts to act again: the bar closes to the pill all the same.
        rig.apply(.state(.acting))
        #expect(rig.content == .working(listening: false))
        // A real reply beside the task still brings it back, and takes the notice's place.
        rig.apply(.aside("Domani piove.", done: true))
        #expect(rig.beside == ["Domani piove."])
    }

    @Test("It waits for its place as long as it takes: the last one, then for its reading time")
    func waitsForRoom() {
        let over = "Dettatura finita: il cursore non è più dov'era."
        let rig = NoticeRig()
        rig.apply(.heard("invia la mail"), .state(.awaitingConfirmation), .voiceNotice(refused))
        rig.scheduler.advance(by: 300)
        rig.apply(.voiceNotice(over))
        rig.scheduler.advance(by: 300)
        #expect(rig.beside.isEmpty)
        rig.apply(.state(.thinking))
        #expect(rig.beside == [over])
        rig.scheduler.advance(by: BarModel.readingTime(for: over))
        #expect(rig.beside.isEmpty && rig.text == BarReducer.thinkingText)
    }

    @Test("«Solo io» changed: that is said however long it takes, whichever event comes first", arguments: [true, false])
    func neverLost(stateFirst: Bool) {
        let rig = NoticeRig()
        rig.apply(voice(onlyOwner: true), .heard("invia la mail"), .state(.awaitingConfirmation))
        if stateFirst { rig.apply(voice(onlyOwner: false), .voiceNotice(gone)) } else { rig.apply(.voiceNotice(gone), voice(onlyOwner: false)) }
        #expect(rig.beside.isEmpty)
        rig.scheduler.advance(by: 300)
        rig.apply(.state(.thinking))
        #expect(rig.beside == [gone])
    }

    @Test("While it waits a new command answers a refusal, even after a switch by hand long before; not that «solo io» changed")
    func answered() {
        for isChange in [false, true] {
            let rig = NoticeRig()
            rig.apply(voice(onlyOwner: true), .heard("invia la mail"), .state(.awaitingConfirmation))
            rig.apply(.voiceNotice(refused))
            if isChange { rig.apply(voice(onlyOwner: false)) }
            rig.apply(.heard("apri Safari"), .state(.thinking))
            #expect(rig.beside == (isChange ? [refused] : []))
        }
    }

    @Test("Esc and a new command take it away like anything said beside")
    func goes() {
        let rig = NoticeRig()
        rig.apply(.voiceNotice(refused), .escapePressed)
        #expect(rig.model.display == nil)
        rig.apply(.voiceNotice(refused), .heard("apri Safari"))
        #expect(rig.beside.isEmpty)
        #expect(rig.content?.utterance == "«apri Safari»")
    }

    @Test("The state of the switch alone shows nothing")
    func silentState() {
        let rig = NoticeRig()
        rig.apply(voice(onlyOwner: true), voice(onlyOwner: false))
        #expect(rig.model.display == nil)
        #expect(rig.scheduler.pendingCount == 0)
    }
}
