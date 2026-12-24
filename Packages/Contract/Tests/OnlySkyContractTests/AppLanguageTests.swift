// The interface's language: one for the whole process, another for one task when a test asks for it.
import Testing
@testable import OnlySkyContract

@Suite("The language OnlySky speaks")
struct AppLanguageTests {
    @Test("Italian until somebody chooses, and each text in the language in force")
    func texts() {
        #expect(AppLanguage.current == .italian)
        #expect(tr("Ferma", "Stop") == "Ferma")
        AppLanguage.$forced.withValue(.english) { #expect(tr("Ferma", "Stop") == "Stop") }
        #expect(tr("Ferma", "Stop") == "Ferma")
    }

    @Test("Only the text asked for is built")
    func lazily() {
        var built: [String] = []
        func text(_ value: String) -> String { built.append(value); return value }
        _ = AppLanguage.$forced.withValue(.english) { tr(text("uno"), text("one")) }
        #expect(built == ["one"])
    }

    @Test("The system's languages: Italian only if it comes first, English for everybody else", arguments: [
        (["it-IT", "en-US"], AppLanguage.italian), (["it"], .italian), (["it-CH", "de-CH"], .italian), (["en-US", "it-IT"], .english),
        (["fr-FR", "it-IT"], .english), ([], .english), (["ita-IT"], .english),
    ])
    func system(preferred: [String], expected: AppLanguage) {
        #expect(AppLanguage.matching(preferred) == expected)
    }

    @Test("What is spoken: both languages for who has both on the Mac, else the interface's", arguments: [
        (["it-IT", "en-US"], AppLanguage.italian, [AppLanguage.italian, .english]), (["en-GB", "it-IT"], .english, [.english, .italian]),
        (["it-IT"], .italian, [.italian]), (["en-US"], .english, [.english]), (["fr-FR"], .english, [.english]), (["en-US"], .italian, [.italian]),
    ])
    func spoken(preferred: [String], interface: AppLanguage, expected: [AppLanguage]) {
        #expect(SpokenLanguages.automatic.resolved(interface: interface, preferred: preferred) == expected)
    }

    @Test("A choice of what is spoken wins over the system")
    func chosen() {
        #expect(SpokenLanguages.english.resolved(interface: .italian, preferred: ["it-IT"]) == [.english])
        #expect(SpokenLanguages.italian.resolved(interface: .english, preferred: ["en-US"]) == [.italian])
        #expect(SpokenLanguages.both.resolved(interface: .english, preferred: []) == [.english, .italian])
    }
}
