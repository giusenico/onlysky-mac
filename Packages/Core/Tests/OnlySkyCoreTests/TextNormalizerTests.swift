import Foundation
import Testing
@testable import OnlySkyCore

@Suite("TextNormalizer")
struct TextNormalizerTests {
    @Test("lowercase, no diacritics, no punctuation, collapsed spaces", arguments: [
        ("Scorri giù.", "scorri giu"),
        ("  SCROLL   DOWN  ", "scroll down"),
        ("Più città, perché?", "piu citta perche"),
        ("Salva con nome…", "salva con nome"),
        ("riapri l'ultima scheda", "riapri l ultima scheda"),
        ("riapri l’ultima scheda", "riapri l ultima scheda"),
        ("e-mail", "e mail"),
        ("cmd+s", "cmd s"),
        ("«Invia»", "invia"),
        ("Ça va? Über!", "ca va uber"),
        ("tab\tand\nnewline", "tab and newline"),
        ("1Password 8", "1password 8"),
        ("🚀 lancia 🚀", "lancia"),
        ("", ""),
        ("   ", ""),
        ("...!?", ""),
    ])
    func normalize(_ input: String, _ expected: String) {
        #expect(TextNormalizer.normalize(input) == expected)
    }

    @Test("Invisible format characters are dropped, compatibility forms are mapped", arguments: [
        ("In\u{200B}via", "invia"),
        ("Del\u{00AD}ete", "delete"),
        ("P\u{2060}ay", "pay"),
        ("In\u{202A}via\u{202C}", "invia"),
        ("Se\u{FE0F}nd", "send"),
        ("a\u{200D}b", "ab"),
        ("𝐃𝐞𝐥𝐞𝐭𝐞", "delete"),
        ("Ｓａｆａｒｉ", "safari"),
        ("ﬁle", "file"),
        ("x²", "x2"),
    ])
    func formatAndCompatibility(_ input: String, _ expected: String) {
        #expect(TextNormalizer.normalize(input) == expected)
    }

    @Test("idempotent")
    func idempotent() {
        for sample in ["Scorri giù.", "Salva con nome…", "Ça va? Über!", "🚀 x"] {
            let once = TextNormalizer.normalize(sample)
            #expect(TextNormalizer.normalize(once) == once)
        }
    }

    @Test("very long input")
    func long() {
        let input = String(repeating: "Àbc, ", count: 10_000)
        let output = TextNormalizer.normalize(input)
        #expect(output.hasPrefix("abc abc"))
        #expect(!output.hasSuffix(" "))
        #expect(output.split(separator: " ").count == 10_000)
    }
}
