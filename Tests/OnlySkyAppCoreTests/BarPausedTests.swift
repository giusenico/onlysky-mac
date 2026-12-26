// A task stopped halfway stays on the bar: «In pausa · di' «continua»», under everything else there is to say, until it waits no longer.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@Suite("Bar: a paused task")
@MainActor
struct BarPausedTests {
    private let scheduler = ManualScheduler()
    private let model: BarModel

    init() {
        model = BarModel(scheduler: scheduler)
        model.mode = .act
        model.continuousListening = true
    }

    /// Suspended by the owner's hands, and what Kit says of it has been read.
    private func suspend() {
        let events: [SessionEvent] = [
            .heard("prenota il volo"), .state(.thinking), .state(.acting), .spoke("Sospeso: hai usato mouse o tastiera."),
            .taskPaused(secondsLeft: 600), .finished(Sample.record), .state(.idle),
        ]
        events.forEach(model.apply)
        #expect(model.display?.content.text == "Sospeso: hai usato mouse o tastiera.")
        scheduler.advance(by: BarModel.maxReadingTime)
    }

    @Test("The pill: an orb and a word of its own, and what to say; in both languages")
    func words() {
        #expect(BarContent.paused.isPill)
        #expect(BarContent.paused.mark == .paused)
        #expect([BarContent.paused.text, BarContent.paused.detail] == ["In pausa", "di' «continua»"])
        AppLanguage.$forced.withValue(.english) {
            #expect([BarContent.paused.text, BarContent.paused.detail] == ["Paused", "say “continue”"])
        }
    }

    @Test("Once what Kit said has been read it takes the place of «In ascolto», listening or not, and stays")
    func atRest() {
        suspend()
        #expect(model.display?.content == .paused)
        model.continuousListening = false
        #expect(model.display?.content == .paused)
        scheduler.advance(by: 500)
        #expect(model.display?.content == .paused)
    }

    @Test("Kit says that it waits no longer: «In ascolto» again, or nothing")
    func over() {
        suspend()
        model.apply(.taskPaused(secondsLeft: nil))
        #expect(model.display?.content == .resting)
        model.continuousListening = false
        #expect(model.display == nil)
    }

    @Test("«Continua» takes it up for ten minutes: then the pill goes by itself, counted again for another task")
    func tooOld() {
        suspend()
        scheduler.advance(by: 300)
        model.apply(.taskPaused(secondsLeft: nil))
        model.apply(.taskPaused(secondsLeft: 600))
        scheduler.advance(by: 599)
        #expect(model.display?.content == .paused)
        scheduler.advance(by: 1)
        #expect(model.display?.content == .resting)
    }

    @Test("Anything else to say goes first: a sentence being said, a chat, a warning; then it is back")
    func underEverything() {
        suspend()
        model.apply(.partial("che ore"))
        #expect(model.display?.content.mark == .listening)
        model.apply(.partial(""))
        #expect(model.display?.content == .paused)
        model.showNotice("Microfono cambiato")
        #expect(model.display?.content.mark == .warning)
        scheduler.advance(by: BarModel.messageTime(for: "Microfono cambiato"))
        #expect(model.display?.content == .paused)
        for event in [SessionEvent.heard("che ore sono?"), .state(.thinking), .spoke("Le undici."), .state(.idle)] { model.apply(event) }
        #expect(model.display?.content.text == "Le undici.")
        scheduler.advance(by: BarModel.minReadingTime)
        #expect(model.display?.content == .paused)
    }

    @Test("Another session knows nothing of it")
    func replaced() {
        suspend()
        model.sessionReplaced()
        #expect(model.display?.content == .resting)
    }
}
