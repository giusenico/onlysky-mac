// The two language settings as stored: who already used OnlySky in Italian keeps it, a new Mac follows the system.
import Foundation
import Testing
import OnlySkyContract
@testable import OnlySkyKit

@Suite("Language settings")
struct LanguageSettingsTests {
    private func store(_ values: [String: Any] = [:]) -> (UserDefaults, String) {
        let name = "onlysky.tests.language.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        for (key, value) in values { defaults.set(value, forKey: key) }
        return (defaults, name)
    }

    @Test("A new Mac follows the system, and goes on following it")
    func newMac() {
        let (defaults, name) = store()
        defer { defaults.removePersistentDomain(forName: name) }
        LanguageSettings.settle(in: defaults, domain: name)
        #expect(defaults.string(forKey: SharedSettings.Key.interfaceLanguage) == "auto")
        defaults.set("guide", forKey: "mode")
        LanguageSettings.settle(in: defaults, domain: name)
        #expect(LanguageSettings.load(from: defaults, domain: name).interface(preferred: ["en-US"]) == .english)
        #expect(LanguageSettings.load(from: defaults, domain: name).interface(preferred: ["it-IT"]) == .italian)
    }

    @Test("Who used it before there was a choice keeps Italian, whatever the Mac's language")
    func existing() {
        let (defaults, name) = store([SharedSettings.Key.monthlyCapUSD: 50.0])
        defer { defaults.removePersistentDomain(forName: name) }
        // The command line only reads: the same answer before the app has written anything.
        #expect(LanguageSettings.load(from: defaults, domain: name).interface(preferred: ["en-US"]) == .italian)
        LanguageSettings.settle(in: defaults, domain: name)
        #expect(defaults.string(forKey: SharedSettings.Key.interfaceLanguage) == "it")
    }

    @Test("A choice is kept, a value nobody wrote is not one")
    func choice() {
        let (defaults, name) = store([SharedSettings.Key.interfaceLanguage: "en", SharedSettings.Key.spokenLanguage: "both"])
        defer { defaults.removePersistentDomain(forName: name) }
        LanguageSettings.settle(in: defaults, domain: name)
        let settings = LanguageSettings.load(from: defaults, domain: name)
        #expect(settings.interface(preferred: ["it-IT"]) == .english)
        #expect(settings.spoken(preferred: ["it-IT"]) == [.english, .italian])
        defaults.set("fr", forKey: SharedSettings.Key.interfaceLanguage)
        defaults.set(3, forKey: SharedSettings.Key.spokenLanguage)
        let odd = LanguageSettings.load(from: defaults, domain: name)
        #expect(odd.interface(preferred: ["it-IT"]) == .italian)
        #expect(odd.spoken(preferred: ["it-IT"]) == [.italian])
    }
}
