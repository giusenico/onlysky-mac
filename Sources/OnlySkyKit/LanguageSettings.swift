// OnlySkyKit — the two language settings: what OnlySky writes in, and what it listens for. The app writes them, the
// command line only reads them.
import Foundation
import OnlySkyContract

public struct LanguageSettings: Equatable, Sendable {
    /// `nil` follows the system.
    public var chosen: AppLanguage?
    public var spokenChoice: SpokenLanguages

    /// How "follow the system" is stored.
    static let automatic = "auto"

    public init(chosen: AppLanguage? = nil, spokenChoice: SpokenLanguages = .automatic) {
        self.chosen = chosen
        self.spokenChoice = spokenChoice
    }

    public func interface(preferred: [String] = Locale.preferredLanguages) -> AppLanguage {
        chosen ?? .matching(preferred)
    }

    public func spoken(preferred: [String] = Locale.preferredLanguages) -> [AppLanguage] {
        spokenChoice.resolved(interface: interface(preferred: preferred), preferred: preferred)
    }

    /// The app's stored choices. Settings with no word on the language come from when OnlySky was only in Italian:
    /// whoever used it then keeps it so.
    public static func load(from defaults: UserDefaults, domain: String = SharedSettings.domain) -> LanguageSettings {
        let stored = defaults.object(forKey: SharedSettings.Key.interfaceLanguage) as? String
        let isOlder = stored == nil && !(defaults.persistentDomain(forName: domain) ?? [:]).isEmpty
        return LanguageSettings(
            chosen: isOlder ? .italian : stored.flatMap(AppLanguage.init(rawValue:)),
            spokenChoice: (defaults.object(forKey: SharedSettings.Key.spokenLanguage) as? String).flatMap(SpokenLanguages.init(rawValue:)) ?? .automatic)
    }

    public static func loadAppSettings() -> LanguageSettings {
        UserDefaults(suiteName: SharedSettings.domain).map { load(from: $0) } ?? LanguageSettings()
    }

    /// The app's first act, before it writes any other setting: from then on the choice is stored, so that `load` can
    /// tell a new Mac from an older OnlySky.
    public static func settle(in defaults: UserDefaults, domain: String = SharedSettings.domain) {
        guard defaults.object(forKey: SharedSettings.Key.interfaceLanguage) == nil else { return }
        defaults.set(load(from: defaults, domain: domain).chosen?.rawValue ?? automatic, forKey: SharedSettings.Key.interfaceLanguage)
    }
}
