// OnlySkyAppCore — the language OnlySky writes in and the ones it listens for, as chosen in the settings («Generale» and «Voce»).
//
// A change is seen at once everywhere. The texts are computed (`tr`), so whatever is drawn again is in the new language; what AppKit
// keeps (menus, window titles) is told by `onInterfaceChange`, and the windows' content starts over (`InCurrentLanguage`).
import Combine
import Foundation
import OnlySkyContract
import OnlySkyKit
import SwiftUI

@MainActor
public final class LanguageModel: ObservableObject {
    /// What was chosen: a language, or to follow the Mac.
    @Published public private(set) var settings: LanguageSettings
    /// The interface's language, now.
    @Published public private(set) var interface: AppLanguage
    /// What OnlySky listens for, the likeliest first.
    public private(set) var spoken: [AppLanguage]

    /// The interface is in another language, already in force: titles kept by AppKit are written again here.
    public var onInterfaceChange: (() -> Void)?
    public var onSpokenChange: (([AppLanguage]) -> Void)?

    /// How `LanguageSettings` stores "follow the Mac".
    private static let automatic = "auto"

    private let store: PreferenceStoring
    /// The Mac's languages, as they were at launch: a change there is followed at the next one.
    private let preferred: [String]
    private let use: (AppLanguage) -> Void

    init(settings: LanguageSettings, store: PreferenceStoring, preferred: [String], use: @escaping (AppLanguage) -> Void) {
        self.settings = settings
        self.store = store
        self.preferred = preferred
        self.use = use
        interface = settings.interface(preferred: preferred)
        spoken = settings.spoken(preferred: preferred)
        use(interface)
    }

    /// The app's first act, before it reads a text or writes a setting: whoever used OnlySky when it was only in Italian keeps it
    /// so, a new Mac gets its own language. `defaults`: the app's own (`AppPreferences.live()`).
    public static func atLaunch(
        in defaults: UserDefaults, domain: String = SharedSettings.domain, preferred: [String] = Locale.preferredLanguages,
        use: @escaping (AppLanguage) -> Void = { AppLanguage.use($0) }
    ) -> LanguageModel {
        LanguageSettings.settle(in: defaults, domain: domain)
        return LanguageModel(settings: .load(from: defaults, domain: domain), store: defaults, preferred: preferred, use: use)
    }

    /// `nil`: as the Mac.
    public func choose(_ language: AppLanguage?) {
        guard language != settings.chosen else { return }
        store.set(language?.rawValue ?? Self.automatic, forKey: SharedSettings.Key.interfaceLanguage)
        settings.chosen = language
        apply()
    }

    public func choose(spoken choice: SpokenLanguages) {
        guard choice != settings.spokenChoice else { return }
        store.set(choice.rawValue, forKey: SharedSettings.Key.spokenLanguage)
        settings.spokenChoice = choice
        apply()
    }

    /// In force first, then told: whoever hears of it reads its texts at once.
    private func apply() {
        let interface = settings.interface(preferred: preferred)
        if interface != self.interface {
            use(interface)
            self.interface = interface
            onInterfaceChange?()
        }
        let spoken = settings.spoken(preferred: preferred)
        if spoken != self.spoken {
            self.spoken = spoken
            onSpokenChange?(spoken)
        }
    }
}

/// A window's content, made again when the language changes: SwiftUI would not know that its texts are others now.
public struct InCurrentLanguage<Content: View>: View {
    @ObservedObject var language: LanguageModel
    let content: Content

    public init(_ language: LanguageModel, content: Content) {
        self.language = language
        self.content = content
    }

    public var body: some View {
        content
            .id(language.interface)
            .environment(\.locale, language.interface.locale)
    }
}

public enum LanguageTexts {
    /// Each language by its own name, whatever the interface's: whoever cannot read this one must still find theirs.
    public static func name(_ language: AppLanguage) -> String {
        switch language {
        case .italian: "Italiano"
        case .english: "English"
        }
    }

    public static func name(_ spoken: SpokenLanguages) -> String {
        switch spoken {
        case .automatic: automatic
        case .italian: name(AppLanguage.italian)
        case .english: name(AppLanguage.english)
        case .both: "\(name(AppLanguage.italian)) + \(name(AppLanguage.english))"
        }
    }

    public static var section: String { tr("Lingua", "Language") }
    public static var interfacePicker: String { tr("Lingua di OnlySky", "OnlySky’s language") }
    static var automatic: String { tr("Automatica", "Automatic") }
    public static var interfaceCaption: String { tr("Automatica: quella del Mac.", "Automatic follows your Mac.") }
    public static var spokenPicker: String { tr("Parli in", "You speak") }
    public static var spokenCaption: String {
        // Kept on one line: a name broken in two reads as two choices.
        let both = name(SpokenLanguages.both).replacingOccurrences(of: " ", with: "\u{00A0}")
        return tr(
            "Automatica: le lingue del Mac. Se passi dall'una all'altra, scegli «\(both)».",
            "Automatic follows your Mac’s languages. If you switch between the two, choose “\(both)”."
        )
    }
}
