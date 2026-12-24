// OnlySkyKit — the languages in force, in words (`onlysky doctor`).
import Foundation
import OnlySkyContract

extension LanguageSettings {
    /// The interface's language, then the ones listened for; each says when it was the system that decided.
    public func effectiveLines(preferred: [String] = Locale.preferredLanguages) -> [String] {
        let bySystem = tr(" (come il sistema)", " (same as the system)")
        let interface = Self.name(interface(preferred: preferred)) + (chosen == nil ? bySystem : "")
        let spoken = spoken(preferred: preferred).map(Self.name).joined(separator: tr(" e ", " and ")) + (spokenChoice == .automatic ? bySystem : "")
        return [
            tr("lingua dell'interfaccia: \(interface)", "interface language: \(interface)"), tr("lingue ascoltate: \(spoken)", "listens for: \(spoken)"),
        ]
    }

    private static func name(_ language: AppLanguage) -> String {
        switch language {
        case .italian: tr("italiano", "Italian")
        case .english: tr("inglese", "English")
        }
    }
}
