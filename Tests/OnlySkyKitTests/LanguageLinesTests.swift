// The lines `onlysky doctor` prints about the languages in force.
import OnlySkyContract
import Testing
@testable import OnlySkyKit

@Suite("Doctor: the languages in force")
struct LanguageLinesTests {
    @Test("the interface and what it listens for, and whether the system decided")
    func lines() {
        let followed = LanguageSettings().effectiveLines(preferred: ["it-IT"])
        #expect(followed == ["lingua dell'interfaccia: italiano (come il sistema)", "lingue ascoltate: italiano (come il sistema)"])
        let chosen = LanguageSettings(chosen: .italian, spokenChoice: .both).effectiveLines(preferred: ["en-US"])
        #expect(chosen == ["lingua dell'interfaccia: italiano", "lingue ascoltate: italiano e inglese"])
    }

    @Test("in English")
    func english() {
        inEnglish {
            let chosen = LanguageSettings(chosen: .english, spokenChoice: .both).effectiveLines(preferred: ["it-IT"])
            #expect(chosen == ["interface language: English", "listens for: English and Italian"])
            let followed = LanguageSettings().effectiveLines(preferred: ["en-US"])
            #expect(followed.first == "interface language: English (same as the system)")
            #expect(followed.allSatisfy { ItalianLeft.found(in: $0).isEmpty })
        }
    }
}
