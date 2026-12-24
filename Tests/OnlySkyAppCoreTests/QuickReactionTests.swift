// Settings › Voce: «Reagisci appena finisci la frase» (`quickReaction`, on by default): Kit
// recognises commands while the owner speaks and starts after a very short pause. Stored under Kit's shared
// key; a change rebuilds the session like any other setting (it restricts nothing).
import Combine
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@Suite("Settings: quick reaction")
@MainActor
struct QuickReactionTests {
    @Test("On by default (Kit's default); its texts")
    func defaults() {
        let settings = SettingsModel(store: InMemoryPreferences())
        #expect(settings.quickReaction == SharedSettings.defaultQuickReaction)
        #expect(settings.quickReaction)
        #expect(settings.configuration.quickReaction)
        #expect(SettingsTexts.quickReactionToggle == "Reagisci appena finisci la frase")
        #expect(SettingsTexts.quickReactionCaption == "Riconosce i comandi mentre parli e parte dopo una pausa brevissima.")
    }

    @Test("Stored under Kit's key, read back, and the session rebuilt once per real change")
    func persists() {
        let store = InMemoryPreferences()
        let first = SettingsModel(store: store)
        var changes = 0
        let token = first.changes.sink { changes += 1 }
        first.setQuickReaction(false)
        first.setQuickReaction(false)
        #expect(changes == 1)
        #expect(PreferenceKey.quickReaction == SharedSettings.Key.quickReaction)
        #expect(SharedSettings.Key.quickReaction == "listening.quickReaction")
        #expect(store.object(forKey: "listening.quickReaction") as? Bool == false)
        let second = SettingsModel(store: store)
        #expect(!second.quickReaction)
        #expect(!second.configuration.quickReaction)
        store.set("sì", forKey: PreferenceKey.quickReaction)
        #expect(SettingsModel(store: store).quickReaction == SharedSettings.defaultQuickReaction)
        token.cancel()
    }

    @Test("Turning it off or on restricts nothing: not a «less permissive» change")
    func notRestrictive() {
        let settings = SettingsModel(store: InMemoryPreferences())
        let before = settings.configuration
        settings.setQuickReaction(false)
        #expect(!settings.configuration.isLessPermissive(than: before))
        #expect(settings.configuration != before)
    }
}
