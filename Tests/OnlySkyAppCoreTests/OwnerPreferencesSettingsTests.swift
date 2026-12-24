// «Le tue preferenze» in the settings: a text box, one preference a line, the same list that is changed in words.
import Foundation
import OnlySkyCore
import Testing
@testable import OnlySkyAppCore
@testable import OnlySkyKit

@Suite("Settings: the owner's preferences")
@MainActor
struct OwnerPreferencesSettingsTests {
    @Test("Written, they are the session's at once and kept; the session is not rebuilt")
    func written() {
        let store = InMemoryPreferences()
        let settings = SettingsModel(store: store)
        #expect(settings.preferencesText.isEmpty && settings.ownerPreferences.lines.isEmpty)
        var rebuilt = 0
        let watch = settings.changes.sink { rebuilt += 1 }
        settings.setPreferencesText("Per la posta uso Outlook\n\n  Rispondi breve ")
        // The box keeps what is being written, blank lines and all.
        #expect(settings.preferencesText == "Per la posta uso Outlook\n\n  Rispondi breve ")
        #expect(settings.ownerPreferences.lines == ["Per la posta uso Outlook", "Rispondi breve"])
        #expect(rebuilt == 0)
        watch.cancel()
        let again = SettingsModel(store: store)
        #expect(again.preferencesText == "Per la posta uso Outlook\nRispondi breve" && again.ownerPreferences.lines == settings.ownerPreferences.lines)
        settings.setPreferencesText("")
        #expect(SettingsModel(store: store).preferencesText.isEmpty)
        store.set(7, forKey: PreferenceKey.ownerPreferences)
        #expect(SettingsModel(store: store).ownerPreferences.lines.isEmpty)
    }

    @Test("Changed in words, the box shows them and they are kept")
    func said() async {
        let store = InMemoryPreferences()
        let settings = SettingsModel(store: store)
        settings.setPreferencesText("Rispondi breve")
        #expect(settings.ownerPreferences.add("Per la posta uso Outlook") == .added)
        for _ in 0..<50 where settings.preferencesText == "Rispondi breve" { await Task.yield() }
        #expect(settings.preferencesText == "Rispondi breve\nPer la posta uso Outlook")
        #expect(SettingsModel(store: store).ownerPreferences.lines == ["Rispondi breve", "Per la posta uso Outlook"])
    }

    @Test("The box takes no more than what every request can carry")
    func limits() {
        let settings = SettingsModel(store: InMemoryPreferences())
        settings.setPreferencesText(String(repeating: "a", count: OwnerPreferences.maxLineLength + 9) + "\nRispondi breve")
        #expect(settings.ownerPreferences.lines.map(\.count) == [OwnerPreferences.maxLineLength, 14])
        settings.setPreferencesText((1...40).map { "Riga \($0)" }.joined(separator: "\n"))
        #expect(settings.preferencesText.split(separator: "\n").count == OwnerPreferences.maxLines)
        settings.setPreferencesText((1...20).map { _ in String(repeating: "b", count: 199) }.joined(separator: "\n"))
        #expect(settings.preferencesText.split(separator: "\n").map(String.init) == settings.ownerPreferences.lines)
    }
}
