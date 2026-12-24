// OnlySkyContract — the languages OnlySky writes and hears in.
//
// Every text a person reads is written once in each language, side by side: `tr("Ferma", "Stop")`. A text kept in a
// `static let` would stay in the language of the first time it was read: use `static var … : String { tr(…) }`.
// What the owner may SAY is not chosen here: the command tables know both languages at once, always.
import Foundation
import Synchronization

public enum AppLanguage: String, CaseIterable, Codable, Sendable {
    case italian = "it"
    case english = "en"

    /// The language of this task alone, whatever the process uses. For tests, which run side by side.
    @TaskLocal public static var forced: AppLanguage?

    private static let chosen = Mutex(AppLanguage.italian)

    /// The language in force. Italian until `use` is called: the app and the command line do it first of all.
    public static var current: AppLanguage { forced ?? chosen.withLock { $0 } }

    public static func use(_ language: AppLanguage) {
        chosen.withLock { $0 = language }
    }

    /// The system's first language if it is Italian, English for everybody else. `preferred` is `Locale.preferredLanguages`.
    public static func matching(_ preferred: [String]) -> AppLanguage {
        preferred.first.flatMap(Self.of) ?? .english
    }

    /// The language of a code such as "it-IT", if it is one of these.
    static func of(_ code: String) -> AppLanguage? {
        AppLanguage(rawValue: String(code.prefix { $0 != "-" && $0 != "_" }).lowercased())
    }

    /// For numbers, dates and the recogniser.
    public var locale: Locale { Locale(identifier: self == .italian ? "it_IT" : "en_US") }
}

/// `italian` or `english`, whichever is in force. Only that one is built.
public func tr(_ italian: @autoclosure () -> String, _ english: @autoclosure () -> String) -> String {
    AppLanguage.current == .italian ? italian() : english()
}

/// What the owner speaks to OnlySky, as chosen in the settings.
public enum SpokenLanguages: String, CaseIterable, Codable, Sendable {
    case automatic = "auto"
    case both
    case italian = "it"
    case english = "en"

    /// The languages to listen for, the likeliest first; never empty. Automatic: both if the Mac has both among its
    /// languages, otherwise the interface's.
    public func resolved(interface: AppLanguage, preferred: [String]) -> [AppLanguage] {
        let both = [interface] + AppLanguage.allCases.filter { $0 != interface }
        switch self {
        case .italian: return [.italian]
        case .english: return [.english]
        case .both: return both
        case .automatic: return Set(preferred.compactMap(AppLanguage.of)).count == both.count ? both : [interface]
        }
    }
}
