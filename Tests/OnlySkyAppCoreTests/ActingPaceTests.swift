// «Velocità»: Calma, Normale, Veloce, in the settings and in words.
import OnlySkyCore
import OnlySkyPlatform
import Testing
@testable import OnlySkyAppCore

@Suite("Settings: how fast OnlySky moves")
@MainActor
struct ActingPaceTests {
    @Test("Normal until asked; chosen, it counts from the next action, is kept, and rebuilds nothing")
    func chosen() {
        let store = InMemoryPreferences()
        let settings = SettingsModel(store: store)
        #expect(settings.pace == .standard && settings.paceInUse.motion == .glide)
        var rebuilt = 0
        let watch = settings.changes.sink { rebuilt += 1 }
        let inUse = settings.paceInUse
        settings.setPace(.fast)
        #expect(settings.pace == .fast && inUse.motion == .jump)
        settings.setPace(.calm)
        #expect(inUse.motion == .calm && rebuilt == 0)
        watch.cancel()
        let again = SettingsModel(store: store)
        #expect(again.pace == .calm && again.paceInUse.motion == .calm)
        store.set("fulminea", forKey: PreferenceKey.pace)
        #expect(SettingsModel(store: store).pace == .standard)
    }

    @Test("In words: one step at a time, and at the end it says so")
    func words() {
        let settings = SettingsModel(store: InMemoryPreferences())
        #expect(settings.applyToPace(.faster) == "Vado più veloce." && settings.pace == .fast)
        #expect(settings.applyToPace(.faster) == "Vado già alla velocità massima." && settings.pace == .fast)
        #expect(settings.applyToPace(.slower) == "Velocità normale." && settings.pace == .standard)
        #expect(settings.applyToPace(.slower) == "Vado più piano." && settings.pace == .calm)
        #expect(settings.applyToPace(.slower) == "Vado già il più piano possibile." && settings.pace == .calm)
        #expect(settings.applyToPace(.standard) == "Velocità normale." && settings.pace == .standard)
        #expect(ActingPace.allCases.map(\.title) == ["Calma", "Normale", "Veloce"])
    }
}
