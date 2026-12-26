// Settings «Risposte» (written replies; spoken only if asked) and «Conferme» (important actions only, or
// also doubtful cases): defaults for new and existing installs, persistence, rebuild rules, texts.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@Suite("Settings: Risposte and Conferme")
@MainActor
struct RepliesConfirmationsTests {
    @Test("New install: replies written, not spoken; confirmations for important actions only")
    func defaults() {
        let settings = SettingsModel(store: InMemoryPreferences())
        #expect(!settings.spokenReplies)
        #expect(settings.safetyProfile == .relaxed)
        #expect(!settings.configuration.spokenReplies)
        #expect(settings.configuration.safetyProfile == .relaxed)
        #expect(settings.configuration.policy.profile == .relaxed)
    }

    @Test("Existing install with voice replies on (old key): still starts written and relaxed, no prompt")
    func existingInstall() {
        let store = InMemoryPreferences()
        store.set(true, forKey: "voiceReplies")
        let settings = SettingsModel(store: store)
        #expect(!settings.spokenReplies)
        #expect(settings.safetyProfile == .relaxed)
        #expect(store.object(forKey: PreferenceKey.spokenReplies) == nil)
        #expect(store.object(forKey: PreferenceKey.safetyProfile) == nil)
    }

    @Test("Both are stored, read back, and rebuild the session; a junk stored profile is relaxed")
    func persist() {
        let store = InMemoryPreferences()
        let first = SettingsModel(store: store)
        var changes = 0
        let token = first.changes.sink { changes += 1 }
        first.setSpokenReplies(true)
        first.setSafetyProfile(.strict)
        first.setSafetyProfile(.strict)          // no-op
        #expect(changes == 2)
        #expect(store.object(forKey: PreferenceKey.spokenReplies) as? Bool == true)
        #expect(store.object(forKey: PreferenceKey.safetyProfile) as? String == "strict")
        let second = SettingsModel(store: store)
        #expect(second.spokenReplies)
        #expect(second.safetyProfile == .strict)
        #expect(second.configuration.policy.profile == .strict)
        store.set("paranoid", forKey: PreferenceKey.safetyProfile)
        #expect(SettingsModel(store: store).safetyProfile == .relaxed)
        withExtendedLifetime(token) {}
    }

    @Test("Asking more (relaxed → strict) applies at once; asking less waits like any other loosening")
    func lessPermissive() {
        let relaxed = SessionConfiguration(
            mode: .act, limits: RunLimits(), excludedBundleIDs: [], sensitiveBundleIDs: [], spokenReplies: false, talkKeyCode: 61
        )
        #expect(relaxed.safetyProfile == .relaxed)
        var strict = relaxed
        strict.safetyProfile = .strict
        #expect(strict.isLessPermissive(than: relaxed))
        #expect(!relaxed.isLessPermissive(than: strict))
        var spoken = relaxed
        spoken.spokenReplies = true
        #expect(!spoken.isLessPermissive(than: relaxed))
        #expect(!relaxed.isLessPermissive(than: spoken))
    }

    @Test("Texts: the two sections, the toggle, the two options with what each one asks")
    func texts() {
        #expect(RepliesTexts.sectionTitle == "Risposte")
        #expect(RepliesTexts.spokenToggle == "Leggi le risposte ad alta voce")
        #expect(RepliesTexts.status(spoken: false, alerts: true) == "Le risposte compaiono scritte sullo schermo. A voce ti dice solo gli avvisi, se il Mac non è muto e nessuno parla.")
        #expect(RepliesTexts.status(spoken: false, alerts: false) == "Le risposte compaiono scritte sullo schermo.")
        for alerts in [true, false] {
            #expect(RepliesTexts.status(spoken: true, alerts: alerts) == "Le risposte compaiono scritte e vengono anche lette ad alta voce (più lento).")
        }
        #expect(ConfirmationTexts.sectionTitle == "Conferme")
        #expect(SafetyProfile.allCases == [.relaxed, .strict])
        #expect(SafetyProfile.relaxed.title == "Solo azioni importanti")
        #expect(SafetyProfile.strict.title == "Chiedi anche nei casi dubbi")
        #expect(SafetyProfile.relaxed.explanation
            == "Chiede conferma per pagamenti, invio di messaggi, eliminazioni, permessi, app sensibili e il Terminale.")
        #expect(SafetyProfile.strict.explanation
            == "Chiede anche per pulsanti sconosciuti, contenuti incollati, indirizzi che non hai detto e scorciatoie.")
        #expect(PreferenceKey.spokenReplies != "voiceReplies")
    }
}

@Suite("Settings: the keys the CLI reads too")
struct RepliesConfirmationsKeysTests {
    @Test("The app writes Kit's keys and starts at Kit's defaults")
    func sharedKeys() {
        #expect(PreferenceKey.spokenReplies == SharedSettings.Key.spokenReplies)
        #expect(PreferenceKey.safetyProfile == SharedSettings.Key.safetyProfile)
        #expect(!SharedSettings.defaultSpokenReplies)
        #expect(SharedSettings.defaultSafetyProfile == .relaxed)
    }
}
