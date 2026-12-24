import Foundation
import OnlySkyContract

/// A transcript together with what the wrong-script guard did to it.
///
/// The contract's `Transcript` has no room for this, so it travels next to it: `transcript` is what the
/// router and the models should use; `originalText` is the text exactly as decoded, for the HUD and the
/// journal.
public struct CheckedTranscript: Sendable, Equatable {
    /// What downstream should use. When `scriptMismatch` is true and a table exists, its text is the Latin
    /// transliteration of `originalText`; otherwise it is `originalText` unchanged, byte for byte (except for
    /// the final "?" that `BlendedTranscriber` can add).
    public let transcript: Transcript
    /// The text exactly as the model produced it.
    public let originalText: String
    /// The decoded letters were predominantly in a script that none of the expected languages uses (for
    /// example Italian written in Cyrillic).
    public let scriptMismatch: Bool
    /// How sure of the text the engine that wrote it was, from 0 to 1; `nil` if it did not say.
    public internal(set) var confidence: Double?

    public init(transcript: Transcript, originalText: String, scriptMismatch: Bool, confidence: Double? = nil) {
        self.transcript = transcript
        self.originalText = originalText
        self.scriptMismatch = scriptMismatch
        self.confidence = confidence
    }
}

/// A transcriber that applies the wrong-script guard and can return the original text alongside.
public protocol ScriptCheckedTranscribing: SpeechTranscribing {
    /// ISO 639-1 codes of the languages the owner speaks ("it", "en").
    var expectedLanguages: [String] { get }
    /// Like `transcribe(samples:)`, whose text equals `transcript.text`, plus the original and the flag.
    func transcribeChecked(samples: [Float]) async throws -> CheckedTranscript
}

/// Detects transcripts written in the wrong script and rewrites them to Latin. Pure functions, no model.
///
/// Parakeet TDT v3 shares one vocabulary across Latin, Cyrillic and Greek. On short clips it can pick the
/// wrong alphabet (live: «Apri Firefox» came back as «Апри Файфокс.»).
///
/// - **Detection.** Only letters count: digits, punctuation, symbols, spaces and combining marks are
///   ignored. A mismatch is when more than half of the letters belong to scripts that none of the expected
///   languages uses. A single Cyrillic word inside an Italian sentence is therefore not a mismatch.
/// - **Recovery.** Without a second model, it uses a deterministic transliteration to Latin: Cyrillic by
///   ISO 9 (soft and hard signs dropped), Greek by ELOT 743. This is applied only when Latin is an expected
///   script and the source script is not. Latin letters, digits and punctuation pass through.
/// - **Never applied** when an expected language uses that script, nor when an expected language's script
///   is unknown to this table (the guard then stays out of the way).
public enum ScriptGuard {
    /// Writing systems the guard distinguishes.
    enum Script: Hashable {
        case latin, cyrillic, greek, other
    }

    /// Applies the guard to `transcript`. Returns it untouched (byte for byte) unless it is a mismatch.
    public static func check(_ transcript: Transcript, expectedLanguages: [String]) -> CheckedTranscript {
        let original = transcript.text
        guard let expected = scripts(of: expectedLanguages), isMismatch(original, expected: expected) else {
            return CheckedTranscript(transcript: transcript, originalText: original, scriptMismatch: false)
        }
        let text = expected.contains(.latin) ? transliterateToLatin(original) : original
        return CheckedTranscript(
            transcript: Transcript(text: text, language: transcript.language, isFinal: transcript.isFinal),
            originalText: original, scriptMismatch: true)
    }

    /// Cyrillic (ISO 9) and Greek (ELOT 743) letters → Latin; everything else unchanged.
    public static func transliterateToLatin(_ text: String) -> String {
        let scalars = Array(text.precomposedStringWithCanonicalMapping.unicodeScalars)
        var output = ""
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            let next = index + 1 < scalars.count ? scalars[index + 1] : nil
            // Greek ου (any accent on υ) is one sound: "ou".
            if let next, "οΟ".unicodeScalars.contains(scalar), "υύΥΎ".unicodeScalars.contains(next) {
                let upperO = scalar == "Ο"
                let upperU = next == "Υ" || next == "Ύ"
                output += upperO ? (upperU ? "OU" : "Ou") : "ou"
                index += 2
                continue
            }
            guard let mapped = latin(for: scalar) else {
                output.unicodeScalars.append(scalar)
                index += 1
                continue
            }
            if mapped.isUpper, mapped.text.count > 1 {
                // "Θέμα" → "Thema", but "ΨΥΧΗ" → "PSYCHI": all caps when the word around it is.
                let atWordEnd = next.map { !isLetter($0) } ?? true
                let wholeWordUpper = isUppercaseLetter(next)
                    || (atWordEnd && isUppercaseLetter(index > 0 ? scalars[index - 1] : nil))
                output += wholeWordUpper ? mapped.text.uppercased() : mapped.text.prefix(1).uppercased() + mapped.text.dropFirst()
            } else {
                output += mapped.isUpper ? mapped.text.uppercased() : mapped.text
            }
            index += 1
        }
        return output
    }

    /// The FluidAudio decoder language hint for `expectedLanguages`. When all of them share one script it
    /// returns a FluidAudio `Language` raw value of that script, otherwise `nil`. FluidAudio's hint
    /// constrains the script, not the language.
    static func decoderLanguageHint(for expectedLanguages: [String]) -> String? {
        let codes = expectedLanguages.map(normalized)
        guard !codes.isEmpty, let scripts = scripts(of: codes), scripts.count == 1, let script = scripts.first
        else { return nil }
        if codes.count == 1, fluidAudioLanguages.contains(codes[0]) { return codes[0] }
        // French adds an English-word blocklist, and Czech/Slovak ban each other's letters: only right when that
        // language is the only one expected.
        if let plain = codes.first(where: { fluidAudioLanguages.contains($0) && !["fr", "cs", "sk"].contains($0) }) {
            return plain
        }
        switch script {
        case .latin: return "en"
        case .cyrillic: return "ru"
        case .greek: return "el"
        case .other: return nil
        }
    }

    // MARK: - Detection

    static func isMismatch(_ text: String, expected: Set<Script>) -> Bool {
        var letters = 0
        var foreign = 0
        for scalar in text.unicodeScalars where isLetter(scalar) {
            letters += 1
            if !expected.contains(script(of: scalar)) { foreign += 1 }
        }
        return letters > 0 && foreign * 2 > letters
    }

    /// The scripts the expected languages are written in; `nil` if any of them is unknown here.
    static func scripts(of languages: [String]) -> Set<Script>? {
        var result: Set<Script> = []
        for code in languages.map(normalized) {
            guard let scripts = languageScripts[code] else { return nil }
            result.formUnion(scripts)
        }
        return result
    }

    static func script(of scalar: Unicode.Scalar) -> Script {
        switch scalar.value {
        case 0x0041...0x024F, 0x1E00...0x1EFF, 0x2C60...0x2C7F, 0xA720...0xA7FF, 0xFF21...0xFF5A: .latin
        case 0x0400...0x052F, 0x1C80...0x1C8F, 0x2DE0...0x2DFF, 0xA640...0xA69F: .cyrillic
        case 0x0370...0x03FF, 0x1F00...0x1FFF: .greek
        default: .other
        }
    }

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true
        default: false
        }
    }

    private static func isUppercaseLetter(_ scalar: Unicode.Scalar?) -> Bool {
        guard let scalar else { return false }
        return scalar.properties.generalCategory == .uppercaseLetter
    }

    private static func normalized(_ code: String) -> String {
        String(code.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "")
    }

    /// FluidAudio 0.18.7 `Language` raw values (`Shared/TokenLanguageFilter.swift`).
    private static let fluidAudioLanguages: Set<String> = [
        "en", "es", "fr", "de", "it", "pt", "ro", "nl", "da", "sv", "fi", "hu", "et", "lv", "lt", "mt",
        "pl", "cs", "sk", "sl", "hr", "bs", "ru", "uk", "be", "bg", "sr", "el",
    ]

    private static let languageScripts: [String: Set<Script>] = {
        var table: [String: Set<Script>] = [:]
        let latin = [
            "en", "it", "es", "fr", "de", "pt", "ro", "nl", "da", "sv", "fi", "hu", "et", "lv", "lt", "mt", "pl",
            "cs", "sk", "sl", "hr", "bs", "ca", "gl", "eu", "ga", "cy", "is", "no", "nb", "nn", "sq", "tr", "az",
            "id", "ms", "vi", "sw", "tl", "af", "lb",
        ]
        for code in latin { table[code] = [.latin] }
        for code in ["ru", "uk", "be", "bg", "mk", "kk", "ky", "tg", "mn"] { table[code] = [.cyrillic] }
        table["sr"] = [.cyrillic, .latin]
        table["el"] = [.greek]
        return table
    }()

    // MARK: - Tables

    private struct Mapped {
        let text: String
        let isUpper: Bool
    }

    private static func latin(for scalar: Unicode.Scalar) -> Mapped? {
        if let text = cyrillic[scalar] ?? greek[scalar] { return Mapped(text: text, isUpper: false) }
        let lower = Character(scalar).lowercased()
        guard lower.unicodeScalars.count == 1, let lowerScalar = lower.unicodeScalars.first, lowerScalar != scalar,
            let text = cyrillic[lowerScalar] ?? greek[lowerScalar]
        else { return nil }
        return Mapped(text: text, isUpper: true)
    }

    /// ISO 9:1995 (GOST 7.79-2000 System A), lowercase. Soft and hard signs are dropped instead of ʹ ʺ.
    private static let cyrillic: [Unicode.Scalar: String] = [
        "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "е": "e", "ё": "ë", "ж": "ž", "з": "z", "и": "i",
        "й": "j", "к": "k", "л": "l", "м": "m", "н": "n", "о": "o", "п": "p", "р": "r", "с": "s", "т": "t",
        "у": "u", "ф": "f", "х": "h", "ц": "c", "ч": "č", "ш": "š", "щ": "ŝ", "ъ": "", "ы": "y", "ь": "",
        "э": "è", "ю": "û", "я": "â",
        // Ukrainian, Belarusian, Serbian, Macedonian
        "і": "ì", "ї": "ï", "є": "ê", "ґ": "g\u{300}", "ў": "ŭ", "ђ": "đ", "ћ": "ć", "ј": "ǰ",
        "љ": "l\u{302}", "њ": "n\u{302}", "џ": "d\u{302}", "ѓ": "ǵ", "ќ": "ḱ", "ѕ": "ẑ",
    ]

    /// ELOT 743 (ISO 843) transcription, letter by letter, lowercase; accents dropped.
    private static let greek: [Unicode.Scalar: String] = [
        "α": "a", "β": "v", "γ": "g", "δ": "d", "ε": "e", "ζ": "z", "η": "i", "θ": "th", "ι": "i", "κ": "k",
        "λ": "l", "μ": "m", "ν": "n", "ξ": "x", "ο": "o", "π": "p", "ρ": "r", "σ": "s", "ς": "s", "τ": "t",
        "υ": "y", "φ": "f", "χ": "ch", "ψ": "ps", "ω": "o",
        "ά": "a", "έ": "e", "ή": "i", "ί": "i", "ό": "o", "ύ": "y", "ώ": "o", "ϊ": "i", "ϋ": "y", "ΐ": "i",
        "ΰ": "y",
    ]
}
