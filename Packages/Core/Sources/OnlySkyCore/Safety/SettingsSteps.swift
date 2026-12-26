// OnlySkyCore — what needs no click in two apps where everything else does (relaxed profile): in System Settings the panes where nothing
// can be lost, exposed or let in, and the way to any pane; in Shortcuts what builds a shortcut, never what runs or shares one.
// Known by the names macOS itself gives, in Italian and in English: with any other name it asks, as before.
import Foundation
import OnlySkyContract

enum SettingsSteps {
    private static let settings = "com.apple.systempreferences"
    private static let shortcuts = "com.apple.shortcuts"

    /// `chord`: canonical. The rules about words, addresses and shortcuts still follow.
    static func needsNoClick(_ action: Action, chord: KeyChord?, target: UIElement?, isSearch: Bool, context: GateContext) -> Bool {
        guard target?.secure != true else { return false }
        switch context.bundleID.lowercased() {
        case settings:
            return isHarmlessPane(context.windowTitle) || onlyFindsPane(action, chord: chord, target: target, isSearch: isSearch)
                || changesLittle(chord: chord, target: target, title: context.windowTitle)
        case shortcuts: return buildsShortcut(action, chord: chord, target: target, context: context)
        default: return false
        }
    }

    // MARK: - System Settings

    private static let harmlessPanes = forms([
        "Aspetto", "Appearance", "Sfondo", "Wallpaper", "Suono", "Sound", "Barra dei menu", "Menu Bar", "Mouse", "Trackpad", "Touch screen",
        "Touch Display", "Controller", "Game Controllers", "Batteria", "Battery",
    ])

    /// Harmless but for something each of them holds: the screen shown on another device, the texts put in place of others and dictation,
    /// the browser that opens every link. There only what is known to be harmless goes, by its role and its name.
    private static let mixedPanes = forms(["Schermi", "Displays", "Scrivania e Dock", "Desktop & Dock", "Tastiera", "Keyboard"])
    private static let plainRoles: Set<String> = ["slider", "checkbox", "switch", "radiobutton", "button", "statictext", "image", "tab", "incrementor"]
    /// Beginnings of the words, in Italian and in English, of what is not.
    private static let graveBeginnings = [
        "duplic", "mirror", "airplay", "estend", "estes", "exten", "utilizz", "use", "connett", "connect", "disconn", "riconn", "reconn", "tv",
        "sostituzion", "replac", "dettatur", "dictat", "sorgent", "input", "browser", "scorciato", "shortcut", "modific", "edit", "change", "cambi",
        "aggiung", "add", "consent", "allow", "abilit", "enable", "link", "condivi", "shar", "avanzat", "advanc", "universal",
    ]
    /// The pop-ups of Desktop & Dock that only move or animate windows, and what they offer.
    private static let dockPopUps = forms([
        "Posizione del Dock sullo schermo", "Dock position on screen", "Animazione della finestra contratta", "Minimized window animation",
        "Azione per il doppio clic sulla barra del titolo della finestra", "Window title bar double-click action",
    ])
    private static let dockChoices = forms([
        "A sinistra", "Left", "A destra", "Right", "In basso", "Bottom", "Effetto genio", "Genie Effect", "Effetto scala", "Scale Effect",
        "Riempi", "Fill", "Ridimensionarla", "Zoom", "Contrarla", "Minimize",
    ])

    private static func changesLittle(chord: KeyChord?, target: UIElement?, title: String?) -> Bool {
        guard let title, mixedPanes.contains(form(title)), let target else { return false }
        if let chord, !chord.modifiers.isEmpty || !(["left", "right", "up", "down", "space"].contains(chord.key)) { return false }
        let name = form(target.label)
        switch ElementRoles.canonical(target.role) {
        case "popupbutton": return dockPopUps.contains(name)
        case "menuitem": return dockChoices.contains(name)
        case let role:
            return plainRoles.contains(role) && !name.isEmpty
                && !name.split(separator: " ").contains { word in graveBeginnings.contains { word.hasPrefix($0) } }
        }
    }

    private static let otherPanes = forms([
        "Schermi", "Displays", "Scrivania e Dock", "Desktop & Dock", "Tastiera", "Keyboard", "Full immersion", "Focus",
        "Generali", "General", "Informazioni", "About", "Accessibilità", "Accessibility", "AirDrop e Continuity", "AirDrop & Continuity",
        "Apple Account", "Bluetooth", "CD e DVD", "CDs & DVDs", "AppleCare e garanzia", "AppleCare & Warranty", "Data e ora", "Date & Time",
        "Famiglia", "Family", "Game Center", "Casa", "Home", "Account internet", "Internet Accounts", "Lingua e zona", "Language & Region",
        "Schermata di blocco", "Lock Screen", "Elementi login", "Login Items", "Elementi login ed estensioni", "Login Items & Extensions",
        "Rete", "Network", "Notifiche", "Notifications", "Stampanti e scanner", "Printers & Scanners", "Gestione dispositivo", "Device Management",
        "Tempo di utilizzo", "Screen Time", "Privacy e sicurezza", "Privacy & Security", "Condivisione", "Sharing", "Siri", "Aggiornamento software",
        "Software Update", "Spotlight", "Disco di Avvio", "Startup Disk", "Spazio", "Storage", "Time Machine", "Touch ID e password",
        "Touch ID & Password", "Trasferisci o inizializza", "Transfer or Reset", "Utenti e gruppi", "Users & Groups", "VPN",
        "Wallet e Apple Pay", "Wallet & Apple Pay", "Wi-Fi",
    ])

    private static func forms(_ names: [String]) -> Set<String> { Set(names.map(form)) }
    private static func form(_ name: String) -> String { TextNormalizer.words(name).joined(separator: " ") }

    static func isHarmlessPane(_ title: String?) -> Bool { title.map { harmlessPanes.contains(form($0)) } ?? false }

    /// What the list of panes and the buttons that open one are made of: never a switch, which may bear the same name.
    private static let paneRoles: Set<String> = ["row", "cell", "statictext", "button", "group", "image", "link"]
    private static let listRoles: Set<String> = ["row", "cell", "outline", "list", "table"]
    private static let readingKeys: Set<String> = ["escape", "tab", "pageup", "pagedown", "home", "end"]

    private static func onlyFindsPane(_ action: Action, chord: KeyChord?, target: UIElement?, isSearch: Bool) -> Bool {
        if let chord {
            if chord == KeyChord(modifiers: [.cmd], key: "f") { return true }
            guard chord.modifiers.isEmpty else { return false }
            if readingKeys.contains(chord.key) || isSearch { return true }
            return ["up", "down"].contains(chord.key) && target.map { listRoles.contains(ElementRoles.canonical($0.role)) } == true
        }
        if case .type = action { return isSearch }
        guard let target else { return false }
        let name = form(target.label)
        return isSearch || paneRoles.contains(ElementRoles.canonical(target.role)) && (harmlessPanes.contains(name) || otherPanes.contains(name))
    }

    // MARK: - Shortcuts

    /// Pressed, these do no more than choose or show: a button does something unless its name is known.
    private static let buildingRoles: Set<String> = [
        "textfield", "textarea", "searchfield", "combobox", "popupbutton", "menubutton", "menuitem", "menubaritem", "statictext", "row", "cell",
        "disclosuretriangle", "outline",
    ]
    /// Pressed by Accessibility, a tile of the library may run its shortcut: only a click selects it.
    private static let runsWhenPressed: Set<String> = ["row", "cell", "statictext", "outline"]
    private static let buildingButtons = forms([
        "Nuovo", "New", "Nuovo comando rapido", "New Shortcut", "Mostra altro", "Show More", "Mostra di più", "Mostra meno", "Show Less",
        "Libreria azioni", "Action Library", "Cancella testo", "Clear text",
    ])
    /// Words of what runs, shares, installs or lets a shortcut act.
    private static let actingWords: Set<String> = [
        "esegui", "riproduci", "avvia", "attiva", "consenti", "condividi", "installa", "importa", "immediatamente", "sempre", "ferma",
        "run", "play", "start", "enable", "allow", "share", "install", "import", "immediately", "always", "stop",
    ]
    private static let buildingChords: [KeyChord] = [
        KeyChord(modifiers: [.cmd], key: "n"), KeyChord(modifiers: [.cmd], key: "f"), KeyChord(modifiers: [.cmd], key: "a"),
        KeyChord(modifiers: [.cmd], key: "c"), KeyChord(modifiers: [.cmd], key: "z"), KeyChord(modifiers: [.cmd, .shift], key: "z"),
    ]

    private static func buildsShortcut(_ action: Action, chord: KeyChord?, target: UIElement?, context: GateContext) -> Bool {
        let writes = target.map(SafetyLexicon.isTextInput) == true
        if let chord {
            if buildingChords.contains(chord) { return true }
            guard chord.modifiers.isSubset(of: [.shift]) else { return false }
            if chord.key == "return" { return writes && !SafetyLexicon.looksLikeCommand(context.typedRun) }
            return writes || readingKeys.contains(chord.key)
        }
        if case .type(_, let text) = action { return writes && !SafetyLexicon.looksLikeCommand(context.typedRun + text) }
        guard let target else { return false }
        guard !acts(target.label), context.containerLabels.first.map(acts) != true else { return false }
        let role = ElementRoles.canonical(target.role)
        if case .press = action, runsWhenPressed.contains(role) { return false }
        return buildingRoles.contains(role) || buildingButtons.contains(form(target.label))
    }

    private static func acts(_ label: String) -> Bool { !actingWords.isDisjoint(with: TextNormalizer.words(label)) }
}

extension SafetyGate {
    /// The window shows a pane of System Settings where nothing can be lost, exposed or let in: even a point nothing describes may be clicked.
    public static func showsHarmlessPane(_ context: GateContext) -> Bool {
        context.bundleID.caseInsensitiveCompare("com.apple.systempreferences") == .orderedSame && SettingsSteps.isHarmlessPane(context.windowTitle)
    }
}
