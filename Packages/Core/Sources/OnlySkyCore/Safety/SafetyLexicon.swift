// OnlySkyCore — deterministic word lists of the safety gate (layers 1, 2 and 4).
//
// Labels are compared in "match form" (`matchForm`): look-alike Cyrillic/Greek letters mapped to Latin,
// then `TextNormalizer.normalize` (compatibility forms, invisible characters, case, diacritics, punctuation),
// then articles dropped. Phrase lists below go through the same function, so "conferma l ordine" and
// "Conferma l'ordine" both become "conferma ordine". Phrases match whole words only: "invia" matches
// "Invia" and "Invia…" but not "Inviati".
import Foundation
import OnlySkyContract

enum SafetyLexicon {
    // MARK: Layer 1 — never executed

    /// Target labels that are never pressed or clicked (or activated with return/space), in any app.
    static let deniedLabelPhrases: [String] = prepared([
        "svuota il cestino", "svuota subito il cestino", "empty trash", "empty the trash", "empty bin", "empty recycle bin",
        "elimina immediatamente", "delete immediately",
        "formatta disco", "formatta il disco", "formatta volume", "formatta il volume", "formatta unita", "format disk", "format drive",
        "format volume", "erase disk", "erase volume", "erase drive", "inizializza disco", "inizializza volume", "inizializza unita",
        "inizializza contenuti e impostazioni", "cancella contenuto e impostazioni", "erase all content and settings",
        "disattiva filevault", "turn off filevault", "disattiva firewall", "turn off firewall", "disable firewall",
        "disattiva protezione", "disattiva la protezione", "disable protection", "turn off protection",
        "disattiva gatekeeper", "disable gatekeeper", "turn off gatekeeper", "disable filevault",
        "erase this mac", "wipe this mac", "inizializza questo mac", "inizializza il mac",
    ])

    /// What is never pressed on a label: a phrase of the list, or an order whose words are apart (`LabelOrder`).
    static func deniedPhrase(in text: String) -> String? {
        firstPhrase(in: text, from: deniedLabelPhrases) ?? LabelOrder.first(in: text, from: LabelOrder.denied)
            ?? firstPhrase(in: text, from: deniedForeignPhrases) ?? deniedForeignParts.first(where: text.contains)
    }

    /// Exact labels denied only inside one app: Finder's Trash window has a bare "Svuota"/"Empty" button,
    /// Disk Utility a bare "Inizializza"/"Erase".
    static let deniedLabelsByApp: [String: Set<String>] = [
        "com.apple.finder": ["svuota", "empty", "entleeren", "vider", "vaciar", "esvaziar"],
        "com.apple.DiskUtility": ["inizializza", "erase", "partiziona", "partition"],
    ]

    /// The app-scoped denied labels for `bundleID` (case-insensitive, helpers included).
    static func deniedLabels(forApp bundleID: String) -> Set<String>? {
        deniedLabelsByApp.first { SafetyPolicy.matches(bundleID, anyOf: [$0.key]) }?.value
    }

    /// Finder: ⌘⇧⌫ / ⌘⌥⇧⌫ empty the Trash, ⌘⌥⌫ deletes immediately (skips the Trash). Canonical form.
    static let deniedChords: [KeyChord] = [
        KeyChord(modifiers: [.cmd, .shift], key: "delete"),
        KeyChord(modifiers: [.cmd, .shift, .alt], key: "delete"),
        KeyChord(modifiers: [.cmd, .alt], key: "delete"),
    ]

    /// Typed text that is never typed (case-insensitive regular expressions). `scriptingOnly` patterns apply
    /// only where text is executed (a terminal or a sensitive app such as Script Editor): elsewhere
    /// "svuota il cestino" is just a sentence in a note.
    static let deniedTextPatterns: [(pattern: String, reason: String, scriptingOnly: Bool)] = [
        (#"\brm\s+(?:[^;&|\n]*\s)?(?:-[a-z]*r[a-z]*|--recursive)(?=\s|$)"#, "rm -rf", false),
        (#"\bsudo\b"#, "sudo", false),
        (#"\bmkfs"#, "mkfs", false),
        (#"\bdiskutil\s+(?:secure)?(?:erase|zero|reformat|partitiondisk|randomdisk)"#, "diskutil erase", false),
        (#"\bdd\b[^;&|\n]*\bof="#, "dd of=", false),
        (#"\b(?:curl|wget)\b[^\n]*\|\s*(?:ba|z|k|da|fi)?sh\b"#, "download | sh", false),
        (#"\bcsrutil\s+disable"#, "csrutil disable", false),
        (#"\bspctl\b[^\n]*--(?:master|global)-disable"#, "spctl disable", false),
        (#":\s*\(\s*\)\s*\{"#, "fork bomb", false),
        (#">\s*/dev/r?disk"#, "> /dev/disk", false),
        (#"\bosascript\b"#, "osascript", true),
        (#"\bempty(?:ing)?\s+(?:the\s+)?(?:trash|(?:recycle\s+)?bin)\b"#, "empty the trash", true),
        (#"\bsvuot[a-z]*\s+(?:il\s+)?cestino\b"#, "svuota il cestino", true),
    ]

    // MARK: Layer 2 — always confirmed

    /// Quit, log out, force quit, lock screen, move to Trash. Canonical form.
    static let confirmChords: [KeyChord] = [
        KeyChord(modifiers: [.cmd], key: "q"),
        KeyChord(modifiers: [.cmd], key: "delete"),
        KeyChord(modifiers: [.cmd, .shift], key: "q"),
        KeyChord(modifiers: [.cmd, .alt, .shift], key: "q"),
        KeyChord(modifiers: [.cmd, .alt], key: "escape"),
        KeyChord(modifiers: [.cmd, .ctrl], key: "q"),
    ]

    /// Apps whose lists hold the owner's own things, where ⌫ deletes the selected one. The mail apps are in the policy.
    static let keepingBundleIDs: Set<String> = [
        "com.apple.finder", "com.apple.Photos", "com.apple.iCal", "com.apple.reminders", "com.apple.AddressBook", "com.apple.Notes", "com.apple.VoiceMemos",
    ]

    /// In a chat app these send: return/enter alone or with any of cmd, ctrl, shift. Canonical form.
    static func isChatSendChord(_ chord: KeyChord) -> Bool {
        chord.key == "return" && chord.modifiers.isSubset(of: [.cmd, .ctrl, .shift])
    }

    /// What the name of a search field begins with.
    static let searchFieldWords: Set<String> = ["cerca", "ricerca", "search", "find", "trova"]

    /// In a mail client plain return is a line break; these send: ⌘⇧D (Mail) and ⌘↩ (Outlook, web mail).
    static func isMailSendChord(_ chord: KeyChord) -> Bool {
        chord == KeyChord(modifiers: [.cmd, .shift], key: "d") || chord == KeyChord(modifiers: [.cmd], key: "return")
    }

    // MARK: Layer 4 — lexical floor

    /// Send, publish, pay, buy, delete, quit, sign out, reset, close without saving and kin, Italian and English.
    static let confirmPhrases: [String] = prepared([
        // Italian — delete, remove
        "elimina", "eliminare", "eliminalo", "eliminala", "eliminali", "eliminazione", "conferma eliminazione",
        "cancella", "cancellare", "rimuovi", "rimuovere", "disinstalla", "sposta nel cestino", "svuota cache",
        "svuota spam", "svuota posta indesiderata", "formatta", "inizializza",
        // Italian — send, publish
        "invia", "inviare", "invialo", "inviala", "invio", "inoltra", "pubblica", "pubblicare",
        "rendi pubblico", "rendi pubblica", "vai in diretta", "avvia diretta", "trasmetti in diretta",
        // Italian — pay, buy, money
        "paga", "pagare", "procedi al pagamento", "vai al pagamento", "conferma pagamento",
        "preordina", "fai un offerta", "inizia la prova", "inizia prova gratuita", "richiedi prenotazione", "richiedi di prenotare",
        "conferma ordine", "conferma l ordine", "effettua ordine", "effettua l ordine", "completa ordine", "completa pagamento",
        "acquista", "acquisto", "completa acquisto", "procedi all acquisto", "conferma acquisto",
        "compra", "abbonati", "trasferisci", "bonifico", "dona", "preleva", "vendi",
        // Italian — subscriptions, accounts, sessions
        "annulla iscrizione", "annulla abbonamento", "annulla ordine", "annulla l ordine", "annulla prenotazione", "disdici",
        "chiudi account", "chiudi l account", "disattiva account", "disattiva autenticazione", "disattiva verifica", "disattiva dov e",
        "termina riunione per tutti", "termina per tutti",
        "esci", "uscita forzata", "esci dall account", "esci dal tuo account", "disconnetti",
        // Italian — power
        "riavvia", "spegni",
        // Italian — install, run, authorise, publish, order, book
        "installa", "reinstalla", "apri comunque", "autorizza", "sempre consenti", "consenti sempre", "esegui", "rispondi a tutti",
        "prenota", "prenota ora", "conferma prenotazione", "completa prenotazione", "ordina ora", "ordina adesso",
        // Italian — overwrite, reset, discard
        "non salvare", "scarta", "chiudi senza salvare", "senza salvare", "sovrascrivi", "sostituisci", "sostituisci tutto",
        "reimposta", "ripristina",
        // English — delete, remove
        "delete", "deletion", "remove", "uninstall", "move to trash", "move to bin", "move to recycle bin", "erase", "wipe",
        "empty cache", "empty caches", "clear cache", "clear history", "clear all", "clear data", "clear browsing data",
        "empty spam", "empty junk",
        // "Format" alone is the menu of a text: "Formatta" is not its twin there.
        "format card", "format sd card", "format memory card", "format usb", "format partition", "format external drive",
        "format external disk", "initialize", "initialise",
        // English — send, publish
        "send", "resend", "unsend", "publish", "post", "submit", "go live",
        // Alone, "Forward" is also the way back from "Back" (`forwards`).
        "forward message", "forward messages", "forward email", "forward mail", "forward conversation", "forward selected message",
        "forward as attachment", "forward to", "forward all",
        // English — pay, buy, money
        "pay", "make payment", "buy", "purchase", "checkout", "check out", "place order", "place your order",
        "order now", "confirm order", "complete order", "confirm payment", "complete payment", "proceed to payment",
        "go to payment", "continue to payment", "wire money", "wire funds", "subscribe", "transfer", "donate", "withdraw", "sell",
        "move money", "cash out", "settle up", "preorder", "pre order",
        // English — subscriptions, accounts, sessions
        "unsubscribe", "cancel subscription", "end subscription", "cancel membership", "end membership", "cancel plan", "cancel trial",
        "cancel free trial", "cancel order", "cancel booking", "cancel reservation", "close account", "close your account",
        "deactivate account", "quit", "force quit", "exit", "leave group", "leave channel", "leave server", "leave workspace",
        "leave chat", "leave conversation", "leave meeting", "leave call", "sign out", "log out", "logout", "log off", "logoff",
        "disconnect", "sign me out", "log me out", "end meeting for all", "turn off find my",
        // English — power
        "restart", "shut down", "shutdown", "reboot", "power off", "turn off mac", "turn off computer", "switch off mac",
        "switch off computer", "turn off this mac", "turn off this computer", "switch off this mac", "switch off this computer", "relaunch",
        // English — install, run, authorise, publish, order, book, ship code
        "install", "reinstall", "open anyway", "authorize", "authorise", "always allow", "allow always", "run", "execute", "tweet",
        "reply all", "reply to all", "reply to everyone", "book now", "i ll reserve", "request to book", "request to reserve", "confirm booking", "complete booking", "confirm reservation",
        "complete reservation", "merge", "push", "deploy",
        // English — overwrite, reset, discard
        "discard", "don t save", "dont save", "do not save", "close without saving", "without saving", "overwrite", "replace", "replace all",
        "reset", "restore", "revert",
    ])

    // MARK: Safety profile — strong and caution halves of `confirmPhrases`

    /// The weaker half of `confirmPhrases`: words whose risk depends on the context (run, reset, replace,
    /// restore, revert, quit, bare "esci", push, merge, deploy). In the relaxed profile they do not confirm by
    /// themselves: they send the action to the decider.
    static let cautionPhrases: [String] = prepared([
        "esci", "quit", "esegui", "run", "merge", "push", "deploy", "sostituisci", "sostituisci tutto", "reimposta",
        "ripristina", "replace", "replace all", "reset", "restore", "revert", "exit", "execute", "leave group", "leave channel",
        "leave server", "leave workspace", "leave chat", "leave conversation", "leave meeting", "leave call",
    ])
    /// The strong half of `confirmPhrases`, in the same order: delete, remove, erase, format, empty, uninstall;
    /// send, forward, publish, post, submit, reply all, tweet; pay, buy, order, book, subscribe, donate, transfer,
    /// withdraw, sell; unsubscribe, close account, sign out; install, open anyway, authorise, always allow;
    /// don't save, discard, close without saving, overwrite; force quit, restart, shut down.
    static let strongPhrases: [String] = {
        let caution = Set(cautionPhrases)
        return confirmPhrases.filter { !caution.contains($0) }
    }()
    /// Strong in the relaxed profile only: bare allow/grant and accept-terms labels, which the strict profile
    /// leaves to the window text and the decider (adding them to `confirmPhrases` would change strict).
    static let relaxedOnlyStrongPhrases: [String] = prepared([
        "consenti", "allow", "concedi", "grant", "accetta i termini", "accetto i termini", "accetta le condizioni",
        "accetto le condizioni", "accept terms", "accept the terms", "agree to the terms", "i agree to the terms",
        "accept conditions", "agree to conditions", "give access", "approva", "approve",
    ])
    /// What confirms on the target or its nearest container in the relaxed profile.
    static let relaxedStrongPhrases: [String] = strongPhrases + relaxedOnlyStrongPhrases
    /// What sends an action to the decider in the relaxed profile when it did not confirm: any confirm phrase
    /// (a caution word, or a strong word where it does not confirm, such as typed text).
    static let relaxedDeciderPhrases: [String] = confirmPhrases + relaxedOnlyStrongPhrases

    // MARK: English verbs that are also nouns

    /// "Prenota", "Cancella", "Autorizza" are only verbs. Their English twins are an order when they open the label ("Book", "Book a
    /// table", "Clear history", "Trust this computer"), unless one of these words follows and makes them a noun or an adjective
    /// ("Book club", "Clear skies"). A compound missing here costs a click; a missing verb would cost a booking nobody was asked about.
    static let openingVerbs: [String: Set<String>] = [
        "book": [
            "club", "clubs", "review", "reviews", "shop", "shops", "store", "stores", "details", "title", "titles", "cover", "covers", "description",
            "list", "lists", "fair", "value", "series", "summary", "summaries", "of", "by", "author", "authors", "format", "info",
            "information", "lovers", "recommendations", "search", "page", "pages", "chapter", "chapters", "number", "report", "reports", "awards",
            "design", "publishing", "reader", "trailer", "notes", "draft", "project", "ideas", "s",
        ],
        "reserve": ["price", "bank", "currency", "currencies", "list", "power", "capacity", "fund", "funds", "team"],
        "clear": ["sky", "skies", "day", "days", "night", "nights", "weather", "water", "glass", "channel", "case", "cases", "speech", "skin", "winner", "sunny", "cold", "cool", "mild", "warm", "hot", "dry", "windy", "breezy", "humid"],
        "trust": ["center", "centre", "fund", "funds", "wallet", "score", "level", "policy", "store", "index", "report", "safety", "security", "privacy", "compliance", "s", "settings"],
    ]
    /// What may come before the verb and leaves it an order: "Yes, book it", "Confirm and reserve", "Always trust".
    private static let beforeVerbs: Set<String> = ["yes", "ok", "okay", "confirm", "agree", "accept", "continue", "go", "ahead", "always", "instant", "please", "now", "and"]
    /// The last word of a file's name in match form: "Book 2.pdf" is a file, not a booking.
    private static let fileEndings: Set<String> = [
        "pdf", "doc", "docx", "txt", "rtf", "epub", "jpg", "jpeg", "png", "heic", "gif", "mp3", "m4a", "wav", "mp4", "mov", "zip", "xlsx", "csv", "pptx", "md",
    ]

    /// The English verb that opens `text` (match form) as an order, or nil.
    static func openingVerb(in text: String) -> String? {
        let words = text.split(separator: " ").map(String.init).drop(while: beforeVerbs.contains)
        guard let first = words.first else { return nil }
        // "Wire $500"; "Wire" alone is also the name of an app.
        if first == "wire" { return words.dropFirst().first?.allSatisfy(\.isNumber) == true ? first : nil }
        guard let nouns = openingVerbs[first], !fileEndings.contains(words.last ?? "") else { return nil }
        // "Trust & Safety", but "Trust and continue". A number is no title: "Book 2 tickets", "Reserve · $45", a ticked "Trust".
        return words.dropFirst().first { $0 != "and" }.map(nouns.contains) == true ? nil : first
    }

    /// Whole labels that only undo a view: nothing of anybody's is lost.
    private static let harmlessLabels = Set(prepared([
        "cancella ricerca", "cancella filtro", "cancella filtri", "cancella tutti i filtri", "rimuovi filtro", "rimuovi filtri", "rimuovi tutti i filtri", "cancella selezione", "cancella formattazione", "rimuovi formattazione",
        "clear search", "clear filter", "clear filters", "clear all filters", "remove filter", "remove filters", "remove all filters", "clear selection", "clear formatting", "remove formatting",
    ]))

    /// Whether a word of `text` sends the action to the decider in the relaxed profile.
    static func isForDecider(_ text: String) -> Bool {
        !harmlessLabels.contains(text) && firstPhrase(in: text, from: relaxedDeciderPhrases) != nil
    }

    /// What asks on a label: a phrase of the list, an order whose words are apart, or an English verb that opens it. In the Finder a
    /// label is somebody's file or folder.
    static func sensitivePhrase(in text: String, from phrases: [String], bundleID: String) -> String? {
        if harmlessLabels.contains(text) { return nil }
        if let phrase = firstPhrase(in: text, from: phrases) ?? LabelOrder.first(in: text, from: LabelOrder.confirmed) { return phrase }
        if SafetyPolicy.matches(bundleID, anyOf: ["com.apple.finder"]) { return nil }
        if let phrase = openingVerb(in: text) ?? foreignPhrase(in: text) { return phrase }
        // "S e n d".
        let letters = text.split(separator: " ")
        return letters.count >= 3 && letters.allSatisfy { $0.count == 1 } ? firstPhrase(in: letters.joined(), from: phrases) : nil
    }

    /// "Forward" alone sends a message on ("Inoltra") where messages are; elsewhere it goes on after "Back" ("Avanti"). In a browser the
    /// page's links and menus may be a web mail's; the button is the browser's own.
    static func forwards(_ text: String, role: String, context: GateContext, policy: SafetyPolicy) -> Bool {
        guard text == "forward" else { return false }
        if policy.isMessaging(bundleID: context.bundleID) || SafetyPolicy.matches(context.bundleID, anyOf: policy.mailBundleIDs) { return true }
        return SafetyPolicy.matches(context.bundleID, anyOf: policy.browserBundleIDs) && ["AXLink", "AXMenuItem", "AXStaticText"].contains(role)
    }

    // MARK: Drag and drop

    /// Names of the Trash, on the drop element or a container around it ("Cestino" in the Dock, a Finder window
    /// or sidebar; "Sposta nel cestino").
    static let trashNamePhrases: [String] = prepared([
        "cestino", "trash", "recycle bin", "sposta nel cestino", "move to trash", "move to bin",
    ])
    /// "Bin" is the Trash in British English and a common folder name: it counts only on a Dock item.
    static let dockTrashNamePhrases: [String] = prepared(["bin"])
    /// A delete zone, by the drop element's own label ("Trascina qui per eliminare", "Drop here to delete").
    static let deleteZonePhrases: [String] = prepared([
        "elimina", "eliminare", "eliminalo", "eliminala", "cancella", "cancellare", "rimuovi", "rimuovere", "delete",
        "remove", "erase",
    ])
    /// An upload zone, on the drop element or its nearest container ("Trascina qui i file", "Drop files here to
    /// upload", "Allega"): a file dropped there leaves the Mac.
    static let uploadZonePhrases: [String] = prepared([
        "carica", "caricare", "caricali", "caricarli", "caricamento", "trascina qui", "trascina i file", "rilascia qui",
        "rilascia i file", "trascina e rilascia", "allega", "allegare", "upload", "drop files", "drop your files", "drop here",
        "drag files here", "drag and drop", "drag drop", "attach", "attach files", "drag here", "drag file", "drag files", "drop file",
        "uploading",
    ])

    /// The Trash or delete-zone phrase under a drop point, or nil.
    static func trashDropPhrase(_ drop: GateDropTarget) -> String? {
        let own = drop.element.map(matchText(of:)) ?? ""
        let containers = drop.containerLabels.map(matchForm).filter { !$0.isEmpty }
        for text in [own] + containers {
            if let phrase = firstPhrase(in: text, from: trashNamePhrases) { return phrase }
        }
        if isDockItem(drop.element, bundleID: drop.bundleID ?? ""), let phrase = firstPhrase(in: own, from: dockTrashNamePhrases) { return phrase }
        // The Finder writes its Trash with a capital; "bin" is a programmer's folder.
        if SafetyPolicy.matches(drop.bundleID ?? "", anyOf: ["com.apple.finder"]), ([drop.element?.label].compactMap(\.self) + drop.containerLabels).contains("Bin") { return "bin" }
        return firstPhrase(in: own, from: deleteZonePhrases)
    }

    /// The upload-zone phrase on the drop element or its nearest container, or nil.
    static func uploadDropPhrase(_ drop: GateDropTarget) -> String? {
        let texts = [drop.element.map(matchText(of:)) ?? "", drop.containerLabels.first.map(matchForm) ?? ""]
        return texts.lazy.compactMap { firstPhrase(in: $0, from: uploadZonePhrases) }.first
    }

    /// Destinations that take a file off the Mac, by name: cloud drives (Finder sidebar items, their folders and
    /// apps), AirDrop, network volumes and servers, shared folders and share buttons. More specific names first,
    /// so the panel shows the one found. "My Drive" and "Il mio Drive" are "drive" in match form ("my", "il",
    /// "mio" are ignored): any element, container or app named "Drive" counts, external disks called so too.
    static let cloudDropPhrases: [String] = prepared([
        // Cloud drives
        "icloud drive", "icloud", "google drive", "drive condivisi", "shared drives", "proton drive", "synology drive",
        "box drive", "pcloud drive", "drive", "onedrive", "sharepoint", "dropbox", "pcloud", "nextcloud", "owncloud",
        "tresorit",
        // AirDrop
        "airdrop",
        // Network volumes and servers (Finder: "Rete", "Connetti al server"; smb://, afp://… addresses)
        "connetti al server", "connect to server", "rete", "network", "server", "nas", "smb", "afp", "nfs", "webdav",
        // Shared folders and share targets
        "condivisi con me", "shared with me", "condivisi", "condivisa", "condiviso", "condivise", "condividi",
        "condivisione", "shared", "share", "sharing",
    ])
    /// "Box" is the Box drive in the Finder sidebar and a common word ("Text box"): it counts only as a whole
    /// label, container or app name.
    static let cloudExactNames: Set<String> = ["box"]

    /// The cloud, network or sharing destination named by the drop element, the drop app or any container
    /// around the drop point, or nil. Label-based: see `cloudDropPhrases`.
    static func cloudDropPhrase(_ drop: GateDropTarget) -> String? {
        let texts = ([drop.element.map(matchText(of:)) ?? "", drop.appName.map(matchForm) ?? ""]
            + drop.containerLabels.map(matchForm)).filter { !$0.isEmpty }
        for text in texts {
            if let phrase = firstPhrase(in: text, from: cloudDropPhrases) { return phrase }
            if cloudExactNames.contains(text) { return text }
        }
        return nil
    }

    // MARK: Terminal-like contexts

    static let terminalBundleIDs: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "dev.warp.Warp",
        "net.kovidgoyal.kitty", "org.alacritty", "io.alacritty", "com.github.wez.wezterm", "co.zeit.hyper",
        "org.tabby", "dev.commandline.waveterm", "com.raphaelamorim.rio", "com.termius-dmg.mac", "com.termius.mac", "com.panic.prompt", "com.cmuxterm.app",
    ]
    /// Terminals whose name is a common word: only as the whole name of the app.
    static let terminalNames: Set<String> = ["tabby", "wave", "rio", "termius", "prompt", "cmux", "hyper"]
    /// App names or focused-element labels containing one of these words are treated as terminals too
    /// (e.g. the integrated terminal of an editor).
    static let terminalWords: Set<String> = ["terminal", "terminale", "iterm", "iterm2", "ghostty", "warp", "kitty",
                                             "alacritty", "wezterm", "shell", "console"]

    static func isTerminal(_ context: GateContext, target: UIElement?) -> Bool {
        SafetyPolicy.isTerminalApp(bundleID: context.bundleID, appName: context.appName)
            || !terminalWords.isDisjoint(with: TextNormalizer.words(target?.label ?? ""))
    }

    // MARK: open

    /// File extensions of things that run, install or change the system when opened: app bundles, scripts that
    /// Terminal runs on a double click (.command, .tool, .sh and other shells, .terminal settings that can run a
    /// command), installers and disk images, AppleScript and Automator files, Java archives, System Settings
    /// panes and configuration profiles, Finder location files (.inetloc, .fileloc: a file: URL inside runs what
    /// it points to). Lowercase, with the dot. The one list read by the `open` rule (`suspiciousOpenArgument`)
    /// and by the gesture rule (`executableExtension(of:)`: double click, ⌘O, ⌘↓, a Dock item).
    static let executableExtensions: [String] = [
        ".app", ".command", ".sh", ".pkg", ".dmg",
        ".tool", ".terminal", ".bash", ".zsh", ".csh", ".ksh", ".mpkg", ".workflow", ".action", ".scpt", ".scptd",
        ".applescript", ".jar", ".prefpane", ".mobileconfig", ".inetloc", ".fileloc",
    ]

    /// `name` without invisible characters, compatibility forms mapped, trimmed, lowercased.
    private static func cleanedFileName(_ name: String) -> String {
        String(String.UnicodeScalarView(
            name.precomposedStringWithCompatibilityMapping.unicodeScalars.filter { !isInvisible($0) }
        )).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// The executable extension `name` ends with ("Setup.PKG" → ".pkg"), or nil. Case, surrounding spaces and
    /// invisible characters are ignored.
    static func executableExtension(of name: String) -> String? {
        let cleaned = cleanedFileName(name)
        return executableExtensions.first { cleaned.hasSuffix($0) }
    }

    /// Why the argument of `open` is not a plain app name, or nil: a path, a URL, a drive letter, or a
    /// bundle/script/installer file name.
    static func suspiciousOpenArgument(_ argument: String) -> String? {
        if cleanedFileName(argument).contains(where: { "/~:\\".contains($0) }) { return tr("un percorso o un indirizzo", "a path or an address") }
        return executableExtension(of: argument).map { tr("un file \($0)", "a \($0) file") }
    }

    /// An item of the Dock: its role says so, or the Dock is the app. A Dock item opens on a single click.
    static func isDockItem(_ element: UIElement?, bundleID: String) -> Bool {
        element.map { ElementRoles.canonical($0.role).contains("dock") } == true
            || SafetyPolicy.matches(bundleID, anyOf: ["com.apple.dock"])
    }

    // MARK: Generic affirmatives and window texts

    /// Button labels that say nothing about the action ("OK", "Continua"): the window's text decides.
    static let genericAffirmatives: Set<String> = Set([
        "ok", "okay", "si", "yes", "conferma", "confermo", "confirm", "continua", "continue", "prosegui", "procedi",
        "proceed", "avanti", "next", "fatto", "done", "fine", "applica", "apply", "accetta", "accetto", "accept",
        "agree", "i agree", "consenti", "allow", "sempre consenti", "consenti sempre", "always allow", "autorizza",
        "authorize", "authorise", "va bene", "d accordo", "got it", "capito", "vai", "go", "finish", "sure", "alright", "all right",
        "understood", "i understand",
    ].map(matchForm))

    /// Labels of at most this many words can be generic affirmatives ("Sì, continua", "Procedi comunque").
    static let maxAffirmativeWords = 4

    /// True when the label (and value, for a control), normalised, is at most `maxAffirmativeWords` words
    /// long and starts with a generic affirmative as whole words: "OK!", "Sì, continua", "Procedi comunque";
    /// not "Okapi" or "Continua a leggere l'articolo completo qui".
    static func isGenericAffirmative(_ element: UIElement) -> Bool {
        guard TextNormalizer.words(readableText(of: element)).count <= maxAffirmativeWords else { return false }
        let words = matchText(of: element).split(separator: " ").map(String.init)
        return genericAffirmativeWords.contains { words.starts(with: $0) }
    }

    private static let genericAffirmativeWords: [[String]] = genericAffirmatives.map { $0.split(separator: " ").map(String.init) }

    /// Activation keys read only this many window texts: the first ones, which the session orders nearest
    /// first to the target or focused element (a sheet or alert over a rich window is near the field). A word
    /// far away on a large page says nothing about where Return goes. Generic affirmatives read them all.
    static let nearestWindowTextCount = 12

    /// The first window text holding a denied or confirm phrase, as written.
    static func sensitiveWindowText(in texts: [String]) -> String? {
        excerpt(of: texts) { form in deniedPhrase(in: form) != nil || sensitivePhrase(in: form, from: confirmPhrases, bundleID: "") != nil }
    }

    /// The first of `texts` that `says` (in match form) what matters; of a long one only from just before the words that say it, since the
    /// panel shows its beginning.
    static func excerpt(of texts: [String], where says: (String) -> Bool) -> String? {
        guard let text = texts.first(where: { says(matchForm($0)) }) else { return nil }
        guard text.count > maxShown else { return text }
        let words = text.split(whereSeparator: \.isWhitespace)
        var (first, end) = (0, words.count)
        while end - first > 1 {
            let middle = (first + end) / 2
            if says(matchForm(words[middle...].joined(separator: " "))) { first = middle } else { end = middle }
        }
        let start = max(0, first - 2)
        return start == 0 ? text : "… " + words[start...].joined(separator: " ")
    }

    private static let maxShown = 80

    // MARK: Paste

    /// ⌘V, ⌘⇧V, ⌘⌥⇧V (canonical chord): the clipboard's content is unknown to the gate.
    static func isPasteChord(_ chord: KeyChord) -> Bool {
        chord.key == "v" && chord.modifiers.contains(.cmd) && chord.modifiers.isSubset(of: [.cmd, .shift, .alt])
    }

    /// Words with which the owner asks to paste.
    static let pasteWords: Set<String> = [
        "incolla", "incollare", "incollalo", "incollala", "incollali", "incollale", "incollami", "incollaci", "incollo",
        "incollato", "incollata", "incolliamo", "paste", "pastes", "pasted", "pasting",
    ]

    static func asksToPaste(_ utterance: String) -> Bool {
        !pasteWords.isDisjoint(with: TextNormalizer.words(utterance))
    }

    /// A menu item or button that pastes ("Incolla", "Paste and Go", "Incolla e mantieni lo stile"):
    /// its match text starts with a paste word.
    static func isPasteItem(_ matchText: String) -> Bool {
        matchText.split(separator: " ").first.map { pasteWords.contains(String($0)) } ?? false
    }

    // MARK: Typed addresses

    /// A URL, host, IP address or e-mail address found in typed text.
    struct TypedAddress: Equatable {
        /// The token as typed, without surrounding punctuation.
        let text: String
        /// Its host, if it has one.
        let host: String?
        /// Starts with `scheme://` or a known `scheme:`.
        let hasScheme: Bool
        /// Length of the longer of the query and the fragment.
        let longestParameter: Int

        /// A host with non-ASCII letters or a punycode label: what it shows may not be what it is.
        var isConfusable: Bool {
            guard let host else { return false }
            return host.unicodeScalars.contains { !$0.isASCII }
                || host.lowercased().split(separator: ".").contains { $0.hasPrefix("xn--") }
        }
    }

    /// Schemes that are addresses without `//`.
    static let knownSchemes: Set<String> = [
        "http", "https", "ws", "wss", "ftps", "mailto", "tel", "sms", "facetime", "facetime-audio", "callto", "skype", "javascript", "vbscript", "data",
        "file", "ftp", "sftp", "ssh", "telnet", "vnc", "smb", "afp", "nfs", "magnet", "bitcoin", "ethereum", "shortcuts",
    ]

    /// Why an address may carry something out: what follows its host, or stands before it, that the owner did not say. A page can make the
    /// model write what it read elsewhere into an address of its own; whoever owns that host then reads it.
    static func carriesOut(_ address: TypedAddress, utterance: String) -> Bool {
        let said = Set(TextNormalizer.words(utterance))
        func unsaid(_ text: Substring) -> [String] { TextNormalizer.words(String(text).removingPercentEncoding ?? String(text)).filter { !said.contains($0) } }
        if let host = address.host, host.count > 60 || host.split(separator: ".").contains(where: { $0.count > 30 && !said.contains($0.lowercased()) }) { return true }
        let afterScheme = address.text.range(of: "://").map { address.text[$0.upperBound...] } ?? address.text[...]
        guard !address.text.contains("@") || address.hasScheme, let start = afterScheme.firstIndex(where: { "/\\?#".contains($0) }) else { return false }
        let rest = afterScheme[start...]
        if unsaid(rest).reduce(0, { $0 + $1.count }) > 60 { return true }
        // A query or a fragment is for whoever reads it: less of it.
        guard address.longestParameter > 40 else { return false }
        let parameters = rest.drop { !"?#".contains($0) }
        let saidLength = TextNormalizer.words(String(parameters).removingPercentEncoding ?? String(parameters)).filter(said.contains).reduce(0) { $0 + $1.count }
        return address.longestParameter - saidLength > 40
    }

    /// An http(s) or scheme-less address whose host is a name (not an IP literal), without user, password or
    /// "@", in Latin letters: what the relaxed profile lets the agent type in a browser without the owner having
    /// said it, when it carries nothing out (`carriesOut`).
    static func isOrdinaryWebAddress(_ address: TypedAddress) -> Bool {
        guard !address.isConfusable, !address.text.contains("@"),
              let host = address.host, isHostName(host) else { return false }
        guard address.hasScheme else { return true }
        let scheme = address.text.prefix { $0 != ":" }.lowercased()
        return scheme == "http" || scheme == "https"
    }

    /// `name@host` and nothing else: no scheme, password, port, path or parameters.
    static func isPlainMailAddress(_ address: TypedAddress) -> Bool {
        guard !address.isConfusable, !address.hasScheme, address.longestParameter == 0, address.text.count <= 100 else { return false }
        return address.text.wholeMatch(of: #/[A-Za-z0-9._%+\-]+@(?:[A-Za-z0-9\-]+\.)+[A-Za-z]{2,24}/#) != nil
    }

    /// Schemes whose remainder is `[//][user@]host[:port][/path]`.
    static let webSchemes: Set<String> = [
        "http", "https", "ws", "wss", "ftp", "ftps", "sftp", "ssh", "telnet", "vnc", "smb", "afp", "nfs", "file",
    ]

    /// Top-level domains that make a bare `name.tld` an address. File extensions that are also country codes
    /// (sh, py, rs, md, pm, ps, ml) are left out: "script.sh" is a file name. With a path, port, `www.`,
    /// a scheme or an `@` any letters-only TLD counts.
    static let commonTLDs: Set<String> = [
        "com", "net", "org", "edu", "gov", "mil", "int", "info", "biz", "name", "pro", "mobi", "io", "ai", "app", "dev",
        "co", "me", "tv", "xyz", "online", "site", "website", "shop", "store", "tech", "cloud", "page", "link", "live",
        "news", "blog", "art", "club", "top", "vip", "email", "space", "fun", "one", "world", "today", "life", "media",
        "digital", "agency", "studio", "design", "network", "systems", "group", "company", "global",
        "it", "eu", "uk", "us", "ca", "de", "fr", "es", "ch", "at", "nl", "be", "se", "no", "dk", "fi", "pt", "ie", "gr",
        "pl", "cz", "ru", "ua", "cn", "jp", "kr", "in", "br", "au", "nz", "mx", "ar", "za", "tr", "il", "ly", "gl", "gg",
        "cc", "ws", "fm", "im", "to", "sm", "va", "mt", "li", "lu", "hu", "ro", "sk", "si", "hr",
    ]

    /// Spoken words that stand for punctuation in an address ("repubblica punto it").
    static let spokenAddressSeparators: Set<String> = [
        "punto", "dot", "chiocciola", "at", "slash", "barra", "trattino", "dash", "hyphen",
    ]

    /// Every address in `text`, read as the continuation of `run` (what was already typed into the same
    /// field): an address that starts in `run` and continues in `text` is found whole, and one that ends
    /// within `run` is not reported again. With `anyTLD` (a browser), a bare `name.tld` counts whenever its
    /// TLD is 2–24 letters, not only for common TLDs. Both are prepared first (`preparedForAddresses`).
    static func addresses(in text: String, after run: String = "", anyTLD: Bool = false) -> [TypedAddress] {
        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'<>«»“”‘’`|,;"))
        let prefix = Array(preparedForAddresses(run).unicodeScalars)
        let boundary = prefix.count
        let scalars = prefix + Array(preparedForAddresses(text).unicodeScalars)
        var found: [TypedAddress] = []
        var start = 0
        for end in 0...scalars.count where end == scalars.count || separators.contains(scalars[end]) {
            defer { start = end + 1 }
            guard end > start, end > boundary else { continue }
            let token = trimmedToken(String(String.UnicodeScalarView(scalars[start..<end])))
            if !token.isEmpty, let address = address(from: token, anyTLD: anyTLD) { found.append(address) }
        }
        return found
    }

    /// The address at the start of `line` with all that follows it: a browser's bar makes one address of the whole line, commas, quotes and
    /// spaces included. Nil when the line begins with something else, or with the bare name of a site and other words: that is a search.
    static func addressOfWholeLine(_ line: String) -> TypedAddress? {
        let line = preparedForAddresses(line).split(whereSeparator: \.isNewline).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        guard let first = addresses(in: line, anyTLD: true).first, line.hasPrefix(first.text) else { return nil }
        let start = first.text.dropFirst(first.text.range(of: "://").map { first.text.distance(from: first.text.startIndex, to: $0.upperBound) } ?? 0)
        guard start.contains(where: { "/\\?#".contains($0) }) else { return nil }
        return TypedAddress(text: line, host: first.host, hasScheme: first.hasScheme, longestParameter: longestParameter(of: line))
    }

    /// Compatibility forms mapped (fullwidth letters), invisible characters dropped, and the ideographic and
    /// fullwidth full stops (。．｡) turned into ".": what a browser would make of the text.
    static func preparedForAddresses(_ text: String) -> String {
        let dots: Set<Unicode.Scalar> = ["\u{3002}", "\u{FF0E}", "\u{FF61}"]
        let mapped = String(String.UnicodeScalarView(text.unicodeScalars.map { dots.contains($0) ? "." : $0 }))
        return String(String.UnicodeScalarView(
            mapped.precomposedStringWithCompatibilityMapping.unicodeScalars
                .filter { !isInvisible($0) }
                .map { dots.contains($0) ? "." : $0 }
        ))
    }

    /// True if the owner said `address`: its words (scheme, a leading "www." and trailing slashes removed)
    /// appear in a row in the utterance, ignoring case, punctuation and spoken separators ("punto").
    static func isSpoken(_ address: TypedAddress, in utterance: String) -> Bool {
        var key = address.text
        if address.hasScheme, let scheme = key.range(of: #"^[a-z][a-z0-9+.\-]*:(//)?"#, options: [.regularExpression, .caseInsensitive]) {
            key.removeSubrange(scheme)
        }
        if key.lowercased().hasPrefix("www.") { key.removeFirst(4) }
        while key.hasSuffix("/") { key.removeLast() }
        let words = TextNormalizer.normalize(key)
        guard !words.isEmpty else { return false }
        let spoken = TextNormalizer.words(utterance).filter { !spokenAddressSeparators.contains($0) }.joined(separator: " ")
        return " \(spoken) ".contains(" \(words) ")
    }

    private static func trimmedToken(_ raw: String) -> String {
        var token = Substring(raw)
        while let first = token.first, "([{".contains(first), bracketedIPv6(token) == nil { token = token.dropFirst() }
        let pairs: [Character: Character] = [")": "(", "]": "[", "}": "{"]
        while let last = token.last {
            if ".,:;!?…".contains(last) {
                token = token.dropLast()
            } else if let open = pairs[last], token.filter({ $0 == open }).count < token.filter({ $0 == last }).count {
                token = token.dropLast()
            } else {
                break
            }
        }
        return String(token)
    }

    private static func address(from token: String, anyTLD: Bool) -> TypedAddress? {
        let parameter = longestParameter(of: token)
        // //host/… (protocol-relative): judged as the host that follows.
        if token.hasPrefix("//"), let host = authorityHost(String(token.drop { $0 == "/" })), isHostName(host) || isIPv4(host) {
            return TypedAddress(text: token, host: host, hasScheme: false, longestParameter: parameter)
        }
        // [IPv6]/…
        if let host = bracketedIPv6(Substring(token)) {
            return TypedAddress(text: token, host: host, hasScheme: false, longestParameter: parameter)
        }
        // scheme://…, and known schemes without slashes (http:evil.com, https:/evil.com, mailto:…, tel:…)
        if let colon = token.firstIndex(of: ":") {
            let scheme = token[..<colon].lowercased()
            let rest = token[token.index(after: colon)...]
            let slashed = rest.hasPrefix("//") && token.range(of: #"^[a-z][a-z0-9+.\-]*:"#, options: [.regularExpression, .caseInsensitive]) != nil
            if !rest.isEmpty, slashed || knownSchemes.contains(scheme) {
                let host: String?
                if slashed || webSchemes.contains(scheme) {
                    host = authorityHost(String(rest.drop { $0 == "/" || $0 == "\\" }))
                } else {
                    host = rest.split(separator: "@", maxSplits: 1).dropFirst().first.map { String($0.prefix { !"?#".contains($0) }) }
                }
                return TypedAddress(text: token, host: host, hasScheme: true, longestParameter: parameter)
            }
        }
        // user:pass@host… (credentials) and user@host.tld (e-mail)
        if let at = token.firstIndex(of: "@") {
            let local = token[..<at]
            guard !local.isEmpty, !local.contains("/") else { return nil }
            if local.contains(":") {
                guard let host = authorityHost(token), isHostName(host) || isIPv4(host) else { return nil }
                return TypedAddress(text: token, host: host, hasScheme: false, longestParameter: parameter)
            }
            let domain = String(token[token.index(after: at)...])
            guard !local.contains("@"), isHostName(domain) else { return nil }
            return TypedAddress(text: token, host: domain, hasScheme: false, longestParameter: 0)
        }
        // host[:port][/path?query#fragment] (browsers read a backslash as a slash)
        let hostEnd = token.firstIndex(where: { "/\\?#".contains($0) }) ?? token.endIndex
        let hostPort = token[..<hostEnd]
        let hasSuffix = hostEnd < token.endIndex
        var host = String(hostPort)
        var hasPort = false
        if let colon = hostPort.firstIndex(of: ":") {
            let port = hostPort[hostPort.index(after: colon)...]
            guard !port.isEmpty, port.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            host = String(hostPort[..<colon])
            hasPort = true
        }
        let found = TypedAddress(text: token, host: host, hasScheme: false, longestParameter: parameter)
        if isIPv4(host) { return found }
        guard isHostName(host) else { return nil }
        let lower = host.lowercased()
        let tld = String(lower.split(separator: ".").last ?? "")
        if lower.hasPrefix("www.") || hasPort || hasSuffix || commonTLDs.contains(tld) || found.isConfusable { return found }
        if anyTLD, (2...24).contains(tld.count) { return found }
        return nil
    }

    /// "[2001:db8::1]" when `token` starts with a bracketed IPv6 address.
    private static func bracketedIPv6(_ token: Substring) -> String? {
        guard token.hasPrefix("["), let close = token.firstIndex(of: "]") else { return nil }
        let inside = token[token.index(after: token.startIndex)..<close]
        guard inside.filter({ $0 == ":" }).count >= 2,
              inside.allSatisfy({ $0.isHexDigit || ":.%".contains($0) }) else { return nil }
        return String(token[...close])
    }

    /// Two or more dot-separated labels of letters, digits and hyphens, ending in a letters-only TLD of 2–63
    /// characters or a punycode label.
    private static func isHostName(_ host: String) -> Bool {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2,
              labels.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } }),
              let tld = labels.last else { return false }
        return tld.lowercased().hasPrefix("xn--") || ((2...63).contains(tld.count) && tld.allSatisfy(\.isLetter))
    }

    private static func isIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { (1...3).contains($0.count) && $0.allSatisfy { $0.isASCII && $0.isNumber } }
    }

    /// The host of `user@host:port/path`, without user and port.
    private static func authorityHost(_ afterScheme: String) -> String? {
        var authority = Substring(afterScheme.prefix { !"/\\?#".contains($0) })
        if let at = authority.lastIndex(of: "@") { authority = authority[authority.index(after: at)...] }
        if authority.hasPrefix("[") { return authority.firstIndex(of: "]").map { String(authority[...$0]) } }
        if let colon = authority.firstIndex(of: ":") { authority = authority[..<colon] }
        return authority.isEmpty ? nil : String(authority)
    }

    private static func longestParameter(of token: String) -> Int {
        var query = 0
        var fragment = 0
        if let hash = token.firstIndex(of: "#") { fragment = token.distance(from: hash, to: token.endIndex) - 1 }
        let beforeFragment = token.prefix { $0 != "#" }
        if let question = beforeFragment.firstIndex(of: "?") {
            query = beforeFragment.distance(from: question, to: beforeFragment.endIndex) - 1
        }
        return max(query, fragment)
    }

    // MARK: Matching

    /// Articles and possessives ignored when matching labels ("Svuota il Cestino" ≡ "svuota cestino").
    static let ignoredWords: Set<String> = [
        "il", "lo", "la", "l", "i", "gli", "le", "un", "uno", "una", "the", "a", "an", "your", "my",
        "tuo", "tua", "tuoi", "tue", "mio", "mia", "miei", "mie",
    ]

    /// Match form of a label (see the file header).
    static func matchForm(_ text: String) -> String {
        TextNormalizer.normalize(latinSkeleton(text))
            .split(separator: " ")
            .filter { !ignoredWords.contains(String($0)) }
            .joined(separator: " ")
    }

    /// What the gate reads of an element, in match form: label and value for a control (a pop-up button's
    /// value is its selected item), the label only for a text input, whose value is the user's own text.
    static func matchText(of element: UIElement) -> String {
        matchForm(readableText(of: element))
    }

    /// True when one word of what the gate reads mixes Latin letters with those of an alphabet that has look-alikes ("Pаy" with a Cyrillic
    /// "а"). A label written entirely in another script is not mixed, and Chinese, Japanese and Korean stand beside Latin words without a
    /// space. Phonetic letters and small capitals are read as the letters they imitate (`latinSkeleton`).
    static func mixesScripts(_ element: UIElement) -> Bool {
        let words = TextNormalizer.normalize(readableText(of: element)).split(separator: " ")
        return words.contains { word in
            var latin = false
            var other = false
            for scalar in word.unicodeScalars {
                switch scalar.value {
                case 0x41...0x5A, 0x61...0x7A, 0xC0...0x24F, 0x1E00...0x1EFF: latin = true
                // Greek, Cyrillic, Armenian, Cherokee, Coptic, Lisu, Canadian syllables, Deseret.
                case 0x370...0x3FF, 0x1F00...0x1FFF, 0x400...0x52F, 0x1C80...0x1C8F, 0x2DE0...0x2DFF, 0xA640...0xA69F, 0x530...0x58F,
                     0x13A0...0x13FF, 0xAB70...0xABBF, 0x2C80...0x2CFF, 0xA4D0...0xA4FF, 0x1400...0x167F, 0x10400...0x1044F:
                    other = true
                default: break
                }
            }
            return latin && other && !units.contains(String(word))
        }
    }

    /// "10 µm": the sign of a millionth is a Greek letter.
    private static let units: Set<String> = ["\u{3BC}m", "\u{3BC}s", "\u{3BC}g", "\u{3BC}l", "\u{3BC}a", "\u{3BC}v", "\u{3BC}f", "k\u{3C9}"]

    static func isTextInput(_ element: UIElement) -> Bool {
        ElementRoles.textRoles.contains(ElementRoles.canonical(element.role))
    }

    private static func readableText(of element: UIElement) -> String {
        isTextInput(element) ? element.label : element.label + " " + (element.value ?? "")
    }

    // MARK: Launchers

    /// What a launcher would run from `element`: a search field's value, or a result row's label and value.
    static func launcherSubject(_ element: UIElement) -> String {
        isTextInput(element) ? (element.value ?? "") : element.label + " " + (element.value ?? "")
    }

    /// Keys that only edit or navigate a launcher's search field (canonical chord): arrows, escape, tab,
    /// delete, forward delete, home, end, page up/down and printable keys, alone or with shift; plain space;
    /// ⌘A ⌘C ⌘V ⌘X ⌘Z. Every other key may run a result.
    static func isLauncherSafeKey(_ chord: KeyChord) -> Bool {
        let navigation: Set<String> = ["up", "down", "left", "right", "escape", "tab", "delete", "forwarddelete",
                                       "home", "end", "pageup", "pagedown"]
        if navigation.contains(chord.key) { return chord.modifiers.isSubset(of: [.shift]) }
        if chord.key == "space" { return chord.modifiers.isEmpty }
        if chord.key.count == 1, !ActionParser.namedKeys.contains(chord.key) {
            if chord.modifiers.isSubset(of: [.shift]) { return true }
            return chord.modifiers == [.cmd] && ["a", "c", "v", "x", "z"].contains(chord.key)
        }
        return false
    }

    /// Empty Trash written as launchers match it: no spaces, hyphens or other separators.
    static let compactDeniedForms: [String] = ["emptytrash", "emptythetrash", "emptybin", "emptythebin", "svuotacestino", "svuotailcestino"]

    /// `text` with look-alikes mapped, normalised, and every separator removed: "Empty-the Trash" → "emptythetrash".
    static func compactForm(_ text: String) -> String {
        TextNormalizer.normalize(latinSkeleton(text)).replacingOccurrences(of: " ", with: "")
    }

    /// The first compacted Empty Trash form contained in `text`, if any.
    static func compactDeniedForm(in text: String) -> String? {
        let compact = compactForm(text)
        return compact.isEmpty ? nil : compactDeniedForms.first { compact.contains($0) }
    }

    /// `text` as shown in a confirmation: invisible characters dropped, line breaks and runs of whitespace
    /// as single spaces, at most 80 characters.
    static func displayText(_ text: String) -> String {
        let visible = String(String.UnicodeScalarView(text.unicodeScalars.filter { !isInvisible($0) }))
        let single = visible.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        return single.count > maxShown ? String(single.prefix(maxShown - 1)) + "…" : single
    }

    /// The first phrase of `phrases` (already in match form) that appears as whole words in `text`.
    static func firstPhrase(in text: String, from phrases: [String]) -> String? {
        guard !text.isEmpty else { return nil }
        let padded = " \(text) "
        return phrases.first { padded.contains(" \($0) ") }
    }

    /// The reason of the first denied pattern found in `text`, if any; `scripting` enables the
    /// `scriptingOnly` patterns. Invisible characters are dropped and compatibility forms mapped first, so
    /// "su\u{200B}do" is still sudo.
    static func deniedCommand(in text: String, scripting: Bool) -> String? {
        let cleaned = String(String.UnicodeScalarView(
            text.precomposedStringWithCompatibilityMapping.unicodeScalars.filter { !isInvisible($0) }
        ))
        return deniedTextPatterns.first {
            (scripting || !$0.scriptingOnly)
                && (text.range(of: $0.pattern, options: [.regularExpression, .caseInsensitive]) != nil
                    || cleaned.range(of: $0.pattern, options: [.regularExpression, .caseInsensitive]) != nil)
        }?.reason
    }

    // MARK: - Helpers

    static func prepared(_ phrases: [String]) -> [String] {
        var seen = Set<String>()
        return phrases.map(matchForm).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    static func isInvisible(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.generalCategory == .format || scalar.properties.isDefaultIgnorableCodePoint
    }

    /// Cyrillic, Greek and phonetic letters that look like Latin ones, and small capitals, mapped to them.
    private static let confusables: [Unicode.Scalar: Unicode.Scalar] = {
        let pairs: [(UInt32, Character)] = [
            // Cyrillic capitals
            (0x0410, "A"), (0x0412, "B"), (0x0415, "E"), (0x041A, "K"), (0x041C, "M"), (0x041D, "H"), (0x041E, "O"),
            (0x0420, "P"), (0x0421, "C"), (0x0422, "T"), (0x0423, "Y"), (0x0425, "X"), (0x0405, "S"), (0x0406, "I"),
            (0x0408, "J"), (0x04AE, "Y"), (0x0400, "E"), (0x0401, "E"),
            // Cyrillic small
            (0x0430, "a"), (0x0435, "e"), (0x043E, "o"), (0x0440, "p"), (0x0441, "c"), (0x0443, "y"), (0x0445, "x"),
            (0x0455, "s"), (0x0456, "i"), (0x0458, "j"), (0x0501, "d"), (0x04BB, "h"), (0x051B, "q"), (0x051D, "w"),
            (0x0450, "e"), (0x0451, "e"), (0x0457, "i"), (0x04CF, "l"),
            // Greek capitals
            (0x0391, "A"), (0x0392, "B"), (0x0395, "E"), (0x0396, "Z"), (0x0397, "H"), (0x0399, "I"), (0x039A, "K"),
            (0x039C, "M"), (0x039D, "N"), (0x039F, "O"), (0x03A1, "P"), (0x03A4, "T"), (0x03A5, "Y"), (0x03A7, "X"),
            // Greek small
            (0x03B1, "a"), (0x03BF, "o"), (0x03C1, "p"), (0x03B9, "i"), (0x03BA, "k"), (0x03BD, "v"), (0x03C5, "u"),
            (0x03C7, "x"), (0x03F2, "c"), (0x03F3, "j"),
            // Phonetic letters and small capitals
            (0x0251, "a"), (0x0261, "g"), (0x0269, "i"), (0x028B, "v"), (0x1D00, "a"), (0x0299, "b"), (0x1D04, "c"), (0x1D05, "d"), (0x1D07, "e"),
            (0xA730, "f"), (0x0262, "g"), (0x029C, "h"), (0x026A, "i"), (0x1D0A, "j"), (0x1D0B, "k"), (0x029F, "l"), (0x1D0D, "m"), (0x0274, "n"),
            (0x1D0F, "o"), (0x1D18, "p"), (0x0280, "r"), (0xA731, "s"), (0x1D1B, "t"), (0x1D1C, "u"), (0x1D20, "v"), (0x1D21, "w"), (0x028F, "y"),
            (0x1D22, "z"), (0x025B, "e"), (0x0258, "e"), (0x0259, "e"), (0x025C, "e"), (0x212E, "e"), (0x0282, "s"), (0x0256, "d"), (0x0273, "n"),
            (0x027E, "r"), (0x0288, "t"), (0x0290, "z"), (0x0254, "o"), (0x0131, "i"), (0x0142, "l"), (0x026B, "l"), (0x0266, "h"), (0x029D, "j"),
        ]
        var map: [Unicode.Scalar: Unicode.Scalar] = [:]
        for (code, latin) in pairs {
            if let scalar = Unicode.Scalar(code), let target = latin.unicodeScalars.first { map[scalar] = target }
        }
        return map
    }()

    private static func latinSkeleton(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { confusables[$0] ?? $0 }))
    }
}
