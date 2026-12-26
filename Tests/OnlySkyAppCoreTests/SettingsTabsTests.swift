// The settings window in tabs: the five tabs, the one-line captions, the app lists shown by name and icon
// (a bundle ID that is not installed is shown as it is), and the bundle ID of an app chosen with «Scegli app…».
import AppKit
import Foundation
import OnlySkyCore
import Testing
@testable import OnlySkyAppCore

@MainActor
private final class FakeAppResolver: AppResolving {
    var apps: [String: ResolvedApp] = [:]
    private(set) var lookups: [String] = []

    func resolve(_ bundleID: String) -> ResolvedApp? {
        lookups.append(bundleID)
        return apps[bundleID]
    }

    func icon(for app: ResolvedApp) -> NSImage {
        NSImage(size: NSSize(width: 16, height: 16))
    }
}

@Suite("Settings: tabs and captions")
@MainActor
struct SettingsTabTests {
    @Test("How long a task may take, as people say it")
    func taskTime() {
        #expect([10.0, 60, 70, 121, 300].map(SettingsTexts.seconds) == [
            "Tempo: 10 secondi", "Tempo: 1 minuto", "Tempo: 1 minuto e 10 secondi", "Tempo: 2 minuti e 1 secondo", "Tempo: 5 minuti",
        ])
    }

    @Test("Five tabs, in order: Generale, Voce, Sicurezza, Limiti, Chiave API; each with its own symbol")
    func tabs() {
        #expect(SettingsTab.allCases.map(\.title) == ["Generale", "Voce", "Sicurezza", "Limiti", "Chiave API"])
        #expect(Set(SettingsTab.allCases.map(\.symbolName)).count == 5)
        for tab in SettingsTab.allCases {
            #expect(NSImage(systemSymbolName: tab.symbolName, accessibilityDescription: nil) != nil, "\(tab)")
        }
    }

    @Test("The window is no taller than about 540 pt")
    func size() {
        #expect(SettingsTexts.windowHeight + 28 <= 540)
        #expect(SettingsTexts.windowWidth == 560)
    }

    @Test("Esc twice stops everything; a click or key of yours suspends a task; moving the pointer does not")
    func escapeCaption() {
        #expect(SettingsTexts.talkKeyCaption.hasPrefix("Esc due volte ferma tutto."))
    }

    @Test("One short caption each: a single line of at most about 120 characters")
    func captions() {
        let captions = [
            SettingsTexts.rememberCaption, SettingsTexts.preferencesCaption, SettingsTexts.talkKeyCaption, SettingsTexts.limitsCaption, SettingsTexts.paceCaption,
            SettingsTexts.excludedCaption, SettingsTexts.sensitiveCaption, SettingsTexts.logCaption, SettingsTexts.apiKeyCaption, SettingsTexts.apiKeyWithout,
            ContinuousListeningModel.settingsCaption, SettingsModel.monthlyCapHint,
            RepliesTexts.status(spoken: true, alerts: true), RepliesTexts.status(spoken: false, alerts: true), RepliesTexts.status(spoken: false, alerts: false),
            OwnerVoiceTexts.purpose, OwnerVoiceTexts.learnCaption, OwnerVoiceTexts.learnedCaption, OwnerVoiceTexts.convenience,
            OwnerVoiceTexts.onlyOwnerCaption(available: true), OwnerVoiceTexts.onlyOwnerCaption(available: false),
        ] + SafetyProfile.allCases.map(\.explanation)
        for caption in captions {
            #expect(caption.count <= 120, "\(caption)")
            #expect(!caption.contains("\n"), "\(caption)")
        }
        #expect(ContinuousListeningModel.settingsCaption
            == "All'avvio OnlySky torna subito in ascolto. Le azioni importanti aspettano sempre il tuo clic.")
    }

    @Test("«compito», never «task», in what the owner reads")
    func compito() {
        let visible = [
            SettingsTexts.talkKeyCaption, SettingsTexts.limitsCaption,
            BarReducer.backgroundAfterHoldText, SessionCoordinator.backgroundInterruptedNotice(tasks: 1), SessionCoordinator.backgroundInterruptedNotice(tasks: 2),
        ]
        for text in visible {
            #expect(text.range(of: "task", options: .caseInsensitive) == nil, "\(text)")
        }
        #expect(SettingsTexts.limitsCaption == "Dopo questo tempo dalla tua ultima indicazione il compito si ferma; con «continua» riprende.")
        #expect(SettingsTexts.talkKeyCaption
            == "Esc due volte ferma tutto. Un tuo clic o tasto sospende un compito in corso; muovere il puntatore no.")
        #expect(BarReducer.backgroundAfterHoldText == "Al lavoro in background")
    }
}

@Suite("Settings: apps by name and icon")
@MainActor
struct SettingsAppListTests {
    @Test("Installed apps by name, sorted by name; a missing one falls back to its bundle ID; locks kept")
    func entries() {
        let resolver = FakeAppResolver()
        resolver.apps = [
            "com.apple.Terminal": ResolvedApp(name: "Terminale", url: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")),
            "com.agilebits.onepassword7": ResolvedApp(name: "1Password 7", url: URL(fileURLWithPath: "/Applications/1Password 7.app")),
            "com.apple.Safari": ResolvedApp(name: "safari", url: URL(fileURLWithPath: "/Applications/Safari.app")),
        ]
        let ids: Set<String> = ["com.apple.Terminal", "com.agilebits.onepassword7", "com.apple.Safari", "com.example.missing"]
        let entries = AppListEntry.entries(ids, resolver: resolver, isLocked: { $0 == "com.apple.Terminal" })
        #expect(entries.map(\.name) == ["1Password 7", "com.example.missing", "safari", "Terminale"])
        #expect(entries.map(\.id) == ["com.agilebits.onepassword7", "com.example.missing", "com.apple.Safari", "com.apple.Terminal"])
        #expect(entries.map(\.isInstalled) == [true, false, true, true])
        #expect(entries.map(\.isLocked) == [false, false, false, true])
        #expect(Set(resolver.lookups) == ids)
        #expect(AppListEntry.entries([], resolver: resolver, isLocked: { _ in true }).isEmpty)
    }

    @Test("Same name: ordered by bundle ID, so the list never jumps")
    func ties() {
        let resolver = FakeAppResolver()
        let url = URL(fileURLWithPath: "/Applications/X.app")
        resolver.apps = ["b.app": ResolvedApp(name: "X", url: url), "a.app": ResolvedApp(name: "X", url: url)]
        #expect(AppListEntry.entries(["b.app", "a.app"], resolver: resolver, isLocked: { _ in false }).map(\.id) == ["a.app", "b.app"])
    }

    @Test("A bundle on disk: its name without «.app», its bundle ID from Info.plist; anything else is refused")
    func bundleOnDisk() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("onlysky-apps-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = folder.appendingPathComponent("Prova Uno.app")
        let contents = app.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundleIdentifier": "com.esempio.prova", "CFBundlePackageType": "APPL", "CFBundleName": "Prova"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        #expect(AppBundle.bundleID(at: app) == "com.esempio.prova")
        #expect(AppBundle.displayName(at: app) == "Prova Uno")

        let noPlist = folder.appendingPathComponent("Vuota.app")
        try FileManager.default.createDirectory(at: noPlist, withIntermediateDirectories: true)
        #expect(AppBundle.bundleID(at: noPlist) == nil)
        let plugin = folder.appendingPathComponent("Estensione.bundle/Contents")
        try FileManager.default.createDirectory(at: plugin, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "com.esempio.plugin"], format: .xml, options: 0)
            .write(to: plugin.appendingPathComponent("Info.plist"))
        #expect(AppBundle.bundleID(at: folder.appendingPathComponent("Estensione.bundle")) == nil)
        let notAnApp = folder.appendingPathComponent("documento.txt")
        try Data("x".utf8).write(to: notAnApp)
        #expect(AppBundle.bundleID(at: notAnApp) == nil)
    }

    @Test("Owner's additions first, then installed defaults; locked defaults not installed folded away (nothing removed)")
    func grouping() {
        let resolver = FakeAppResolver()
        let url = URL(fileURLWithPath: "/Applications/X.app")
        resolver.apps = [
            "com.apple.Terminal": ResolvedApp(name: "Terminale", url: url),
            "com.mine.zeta": ResolvedApp(name: "Zeta", url: url),
            "com.apple.ActivityMonitor": ResolvedApp(name: "Monitoraggio Attività", url: url),
        ]
        let locked: Set<String> = ["com.apple.Terminal", "com.apple.ActivityMonitor", "co.zeit.hyper", "com.apple.SecurityAgent"]
        let ids = locked.union(["com.mine.zeta", "com.mine.missing"])
        let groups = AppListEntry.grouped(AppListEntry.entries(ids, resolver: resolver, isLocked: { locked.contains($0) }))
        #expect(groups.shown.map(\.id) == ["com.mine.missing", "com.mine.zeta", "com.apple.ActivityMonitor", "com.apple.Terminal"])
        #expect(groups.folded.map(\.id) == ["co.zeit.hyper", "com.apple.SecurityAgent"])
        #expect(Set(groups.shown.map(\.id) + groups.folded.map(\.id)) == ids)
        #expect(SettingsTexts.foldedTitle(2) == "Altre 2 app protette (non installate)")
        #expect(SettingsTexts.foldedTitle(1) == "Un'altra app protetta (non installata)")
    }

    @Test("Texts of the list")
    func texts() {
        #expect(SettingsTexts.chooseApp == "Scegli app…")
        #expect(SettingsTexts.excludedSection == "App escluse")
        #expect(SettingsTexts.sensitiveSection == "App sensibili")
        #expect(SettingsTexts.locked == "predefinita")
        #expect(SettingsTexts.notInstalled == "non trovata")
    }
}
