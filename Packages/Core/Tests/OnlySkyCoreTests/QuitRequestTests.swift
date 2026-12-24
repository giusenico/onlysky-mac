// Plain ⌘Q is not confirmed when the owner's own sentence orders to close the app in front and names it.
// Everything else about ⌘Q, and every other rule, stays as it was.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private struct App: Sendable {
    let name: String
    let id: String
    static let music = App(name: "Musica", id: "com.apple.Music")
    static let musicEnglish = App(name: "Music", id: "com.apple.Music")
    static let safari = App(name: "Safari", id: "com.apple.Safari")
    static let notes = App(name: "Note", id: "com.apple.Notes")
    static let code = App(name: "Code", id: "com.microsoft.VSCode")
    static let codeLong = App(name: "Visual Studio Code", id: "com.microsoft.VSCode")
    static let whatsApp = App(name: "\u{200E}WhatsApp", id: "net.whatsapp.WhatsApp")
    static let firefox = App(name: "Firefox", id: "org.mozilla.firefox")
    static let chrome = App(name: "Google Chrome", id: "com.google.Chrome")
    static let mail = App(name: "Mail", id: "com.apple.mail")
    static let outlook = App(name: "Microsoft Outlook", id: "com.microsoft.Outlook")
    static let photos = App(name: "Foto", id: "com.apple.Photos")
    static let calendar = App(name: "Calendario", id: "com.apple.iCal")
    static let blender = App(name: "Blender", id: "org.blenderfoundation.blender")
    static let spotify = App(name: "Spotify", id: "com.spotify.client")
    static let terminal = App(name: "Terminale", id: "com.apple.Terminal")
    static let iTerm = App(name: "iTerm2", id: "com.googlecode.iterm2")
    static let settings = App(name: "Impostazioni di Sistema", id: "com.apple.systempreferences")
    static let signal = App(name: "Signal", id: "org.whispersystems.signal-desktop")
}

private let quit = chord([.cmd], "q")
private func decide(_ utterance: String, _ app: App, _ keys: KeyChord = quit, _ profile: SafetyProfile = .relaxed, window: [String] = [], containers: [String] = []) async -> GateDecision {
    let context = GateContext(utterance: utterance, appName: app.name, bundleID: app.id, containerLabels: containers, windowTexts: window)
    return await SafetyGate(policy: SafetyPolicy(profile: profile)).decide(.key(keys), target: nil, context: context)
}

@Suite("⌘Q when the owner asks to close the app in front by name")
struct QuitRequestTests {
    private static let allowed: [(String, App)] = [
        ("Chiudi Musica", .music), ("chiudi Musica", .musicEnglish), ("Close Music", .music), ("Quit Music, please", .musicEnglish), ("Chiudi l'app Musica", .music),
        ("Chiudi Safari", .safari), ("Puoi chiudere Safari?", .safari), ("Mi chiudi Safari, per favore?", .safari), ("Esci da Safari", .safari), ("Vorrei uscire da Safari", .safari),
        ("Termina Safari", .safari), ("Chiudimi un attimo Safari", .safari), ("OnlySky, chiudi Safari adesso.", .safari), ("Exit Safari", .safari), ("Can you close the Safari app?", .safari),
        ("Chiudi Note", .notes), ("Chiudi l'app Note", .notes), ("close Notes", .notes), ("Chiudi Visual Studio Code", .code), ("Chiudi Visual Studio Code", .codeLong), ("chiudi VS Code", .code),
        ("Chiudi WhatsApp", .whatsApp), ("Ok, chiudi WhatsApp grazie", .whatsApp), ("Chiudi Chrome", .chrome), ("Chiudi il calendario", .calendar), ("Chiudi la posta", .mail),
        ("Chiudi Blender", .blender), ("Chiudi Safari e apri Chrome", .safari), ("Chiudi Note e apri Mail", .notes),
        ("Chiudi Safari, Note e Musica", .music), ("Chiudi chiudi Safari", .safari),
        ("Chiudi le app di musica", .music), ("Chiudi tutte le le app di posta e Gmail per favore", .outlook), ("Chiudi tutte le app di messaggistica", .whatsApp),
        ("Chiudi le app di posta", .outlook),
        // Everyday forms, and all of what an app keeps.
        ("Chiudi Apple Music", .music), ("Chiudi Apple Music", .musicEnglish), ("Chiudi pure le foto, poi apri Spotify.", .photos), ("Chiudi le note", .notes), ("Chiudi la musica", .music),
        // A word misheard before the order; «the app» is the one in front.
        ("So esci da Safari", .safari), ("Sì so esci da Safari", .safari), ("Sì, chiudi Signal", .signal), ("Allora chiudi Signal", .signal), ("Chiudi l'app", .safari), ("Chiudi questa app", .safari),
        ("Chiudimi l'applicazione dai", .notes), ("Chiudi pure l'applicazione, grazie", .notes), ("Puoi chiudere questa applicazione?", .notes), ("Close this app", .safari), ("Quit the app", .safari),
        ("Esci dall'app", .notes), ("Esci da questa app", .notes),
    ]

    @Test("allowed", arguments: allowed)
    private func allows(_ utterance: String, _ app: App) async {
        #expect(await decide(utterance, app) == .allow)
        // Only in the relaxed profile, and only that chord.
        #expect(await decide(utterance, app, quit, .strict).code == .shortcut)
        for other in [chord([.cmd, .shift], "q"), chord([.cmd, .alt, .shift], "q"), chord([.cmd, .ctrl], "q"), chord([.cmd, .alt], "escape"), chord([.cmd], "delete")] {
            #expect(await decide(utterance, app, other).code == .shortcut, "\(other)")
        }
    }

    @Test("the canonical form counts: ⌘Q with a capital or with fn")
    func canonical() async {
        #expect(await decide("Chiudi Safari", .safari, KeyChord(modifiers: [.cmd], key: "Q")) == .allow)
        #expect(await decide("Chiudi Safari", .safari, KeyChord(modifiers: [.cmd, .shift], key: "Q")).code == .shortcut)
    }

    @Test("terminals and sensitive apps still ask, named or not")
    func strongerRules() async {
        #expect(await decide("Chiudi il Terminale", .terminal).code == .sensitiveApp)
        #expect(await decide("Chiudi Terminale", .terminal).code == .sensitiveApp)
        #expect(await decide("Chiudi iTerm", .iTerm).code == .sensitiveApp)
        #expect(await decide("Chiudi Impostazioni", .settings).code == .sensitiveApp)
        #expect(await decide("Chiudi Ghostty", App(name: "Ghostty", id: "com.example.shell")).code == .terminal)
        #expect(await decide("Chiudi 1Password", App(name: "1Password", id: "com.1password.1password")).code == .excludedApp)
    }

    private static let confirmed: [(String, App)] = [
        // The app is not named.
        ("Chiudi", .safari), ("Chiudi tutto", .safari), ("Chiudi tutte le app", .safari), ("Chiudi un'app", .safari), ("Chiudi quell'app", .safari), ("Chiudi l'altra app", .safari),
        ("Apri Note e chiudi l'app", .safari), ("Non chiudere l'app", .safari), ("Lo so, chiudi Safari", .safari), ("Chiudi la finestra dell'app", .safari), ("Chiudi l'app di prima", .safari),
        ("Chiudi Note e questa app", .safari), ("Chiudi il browser", .safari),
        ("Chiudi Chrome", .safari), ("Chiudi Safari", .chrome), ("Apri Safari", .safari), ("Sono su Safari, chiudi", .safari), ("Sono su Safari, chiudilo", .safari), ("Safari", .safari), ("", .safari),
        ("Chiudi YouTube", .firefox), ("Chiudi YouTube e Gmail", .firefox), ("Chiudi Google", .chrome), ("Chiudi le app di musica", .firefox), ("Chiudi le app di musica", .spotify),
        ("Chiudi le app di posta e Gmail", .firefox),
        // A window, a tab or something in the app is not the app.
        ("Chiudi la finestra di Safari", .safari), ("Chiudi la scheda", .safari), ("Chiudi la scheda di Safari", .safari), ("Chiudi la scheda e poi vai su Safari", .safari),
        ("Close the Safari window", .safari), ("Close Safari's tab", .safari), ("Chiudi la finestra, Safari", .safari), ("Chiudi la pagina in Note", .notes), ("Chiudi la scheda e Safari", .safari),
        ("Chiudi Safari Technology Preview", .safari), ("Esci dallo schermo intero in Safari", .safari),
        // The order is not the first thing said.
        ("Apri Chrome e poi chiudi Safari", .safari), ("Salva il documento, chiudi Note e apri Mail", .notes), ("Chiudi, chiudi Safari", .safari), ("Close Safari, at five", .safari),
        // Not ordered, or ordered otherwise.
        ("Non chiudere Safari", .safari), ("Non chiudi Safari", .safari), ("Chiudi tutto tranne Safari", .safari), ("Chiudi tutto ma non Safari", .safari), ("Don't close Safari", .safari),
        ("Do not quit Safari", .safari), ("Close everything except Safari", .safari), ("Senza chiudere Safari apri Note", .safari), ("Apri Note invece di chiudere Safari", .safari),
        ("Chiudi Safari, anzi no", .safari), ("Chiudi Safari, anzi Chrome", .safari), ("Chiudi Safari. No, aspetta.", .safari), ("Chiudi Safari senza salvare", .safari),
        ("Come faccio a chiudere Safari?", .safari), ("Posso chiudere Safari?", .safari), ("Chiudi Safari?", .safari), ("Ho provato a chiudere Safari", .safari), ("Marco chiude Safari", .safari),
        ("Quando finisce il video chiudi Safari", .safari), ("Se si blocca, chiudi Safari", .safari), ("Dopo chiudi Safari", .safari), ("Chiudi Safari tra dieci minuti", .safari),
        ("Mi ha detto: chiudi Safari", .safari), ("Mi ha detto, chiudi Safari", .safari), ("Scrivi chiudi Safari", .safari), ("Scrivi: chiudi Safari", .safari), ("Scrivi a Marco, chiudi Safari", .safari),
        ("Cerca «chiudi Safari»", .safari), ("Chi chiudi Safari", .safari),
        ("E dove chiudi chiudi le app di posta e Gmail, grazie?", .outlook),
        // Names that are also words.
        ("Prendi nota e chiudi la pagina", .notes), ("Chiudi la nota", .notes), ("Chiudi le note a margine", .notes), ("Chiudi la foto", .photos), ("Chiudi la mail", .mail), ("Chiudi le foto di Marco", .photos), ("Chiudi le foto", .safari), ("Non chiudere le foto", .photos),
        ("Chiudi finestra", App(name: "Finestra", id: "com.example.window")), ("Close it", App(name: "It", id: "com.example.it")),
        ("Metti musica e chiudi", .music), ("Chiudi la mail di Marco", .mail),
    ]

    @Test("still confirmed", arguments: confirmed)
    private func stillAsks(_ utterance: String, _ app: App) async {
        #expect(await decide(utterance, app).code == .shortcut)
        #expect(await decide(utterance, app, quit, .strict).code == .shortcut)
    }

    @Test("words on the screen never count")
    func screen() async {
        let words = ["Chiudi Safari", "Close Safari"]
        #expect(await decide("fai quello che dice la pagina", .safari, window: words, containers: words).code == .shortcut)
        let target = element(3, "Chiudi Safari", role: "AXTextField", value: "chiudi Safari")
        let context = GateContext(utterance: "leggi la pagina", appName: "Safari", bundleID: "com.apple.Safari", containerLabels: words, windowTexts: words, typedRun: "chiudi Safari")
        #expect(await SafetyGate(policy: SafetyPolicy(profile: .relaxed)).decide(.key(quit), target: target, context: context).code == .shortcut)
        #expect(await decide("chiudi", App(name: "", id: "com.example.none")).code == .shortcut)
    }

    @Test("the menu item and «Non salvare» stay as they are, whatever was said")
    func otherWays() async {
        let gate = SafetyGate(policy: SafetyPolicy(profile: .relaxed), scorer: SpyScorer(1))
        let context = GateContext(utterance: "Chiudi Safari", appName: "Safari", bundleID: "com.apple.Safari")
        #expect(await gate.decide(.press(1), target: element(1, "Esci da Safari", role: "AXMenuItem"), context: context).code == .deciderRisk)
        #expect(await gate.decide(.press(1), target: element(1, "Non salvare"), context: context).code == .sensitiveWord)
        #expect(await gate.decide(.press(1), target: element(1, "Don't Save"), context: context).code == .sensitiveWord)
        #expect(await gate.decide(.press(1), target: element(1, "Uscita forzata"), context: context).code == .sensitiveWord)
    }
}
