// Continuous listening outside the bar's own tests (`BarModelTests`: the «In ascolto» pill, ignored speech;
// `BarReducerTests`: a failure): Kit's status mapping, the cursor ignoring it, the menu-bar icon and the
// guarded menu item.
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@Suite("Continuous listening: Kit's events")
@MainActor
struct ContinuousListeningEventTests {
    @Test("The cursor ignores them")
    func cursor() {
        let cursor = CursorModel(scheduler: ManualScheduler())
        cursor.mode = .act
        cursor.apply(.ignoredSpeech("x"))
        cursor.apply(.continuousListening(.on))
        cursor.apply(.escapePressed)
        cursor.apply(.instructionQueued("anche ieri"))
        #expect(cursor.display == nil)
    }

    @Test("Kit's status maps one to one")
    func mapping() {
        #expect(ListeningSwitchStatus(ContinuousListeningStatus.off) == .off)
        #expect(ListeningSwitchStatus(ContinuousListeningStatus.starting) == .starting)
        #expect(ListeningSwitchStatus(ContinuousListeningStatus.on) == .on)
        #expect(ListeningSwitchStatus(ContinuousListeningStatus.failed("r")) == .failed("r"))
    }
}

@Suite("Menu bar while listening")
struct ContinuousListeningMenuTests {
    @Test("A distinct icon and label while on and idle; the session's own states keep theirs")
    func icon() {
        let listening = StatusPresentation(state: .idle, continuousListening: true)
        #expect(listening.symbolName == "ear")
        #expect(listening.label == "in ascolto")
        #expect(StatusPresentation(state: .idle, continuousListening: false) == StatusPresentation(state: .idle))
        #expect(StatusPresentation(state: .thinking, continuousListening: true) == StatusPresentation(state: .thinking))
    }

    @Test("The menu item: its title, guarded like every action that can open the microphone")
    func item() {
        #expect(StatusMenuLabels.continuousListening == "Ascolto continuo")
        #expect(StatusMenuAction.continuousListening.sensitivity == .guarded)
    }
}
