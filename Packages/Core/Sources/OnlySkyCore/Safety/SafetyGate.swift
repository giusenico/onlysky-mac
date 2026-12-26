// OnlySkyCore — the safety gate every action passes before it runs.
import Foundation
import OnlySkyContract

public enum GateVerdict: Equatable, Sendable {
    case allow
    /// Ask the user in the non-voice confirmation window; carries a short reason in the language of the interface.
    case confirm(String)
    /// Never execute; carries a short reason in the language of the interface.
    case deny(String)
}

public struct SafetyPolicy: Sendable {
    /// No capture and no UI action while one of these apps is frontmost (password managers, banks,
    /// OnlySky itself). `open`, `say`, `ask`, `wait` and `done` stay allowed, so the user can still leave
    /// the app. Matched by `isExcluded(bundleID:)`: case-insensitive, helpers included.
    public var excludedBundleIDs: Set<String>
    /// Every press/click/type/key in these apps needs confirmation. Like every list of the policy, matched
    /// by `SafetyPolicy.matches(_:anyOf:)`: case-insensitive, helpers included.
    public var sensitiveBundleIDs: Set<String>
    /// Chat apps, where return/enter (alone or with cmd, ctrl, shift) and typed text containing a line
    /// break send a message: those need confirmation.
    public var messagingBundleIDs: Set<String>
    /// Whether an app no list has says itself that it is one of those (its category in the App Store's terms).
    public var declaresMessaging: @Sendable (_ bundleID: String) -> Bool = { _ in false }
    /// Mail clients, where return is a line break and only ⌘⇧D and ⌘↩ send: those need confirmation.
    public var mailBundleIDs: Set<String>
    /// Command launchers, which run whatever their search field *matches* (fuzzy, keywords such as Alfred's
    /// `emptytrash`) on return, on ⌘1…⌘9 and other chords, or on a click on a result row, and have built-in
    /// Empty Trash / Restart / Shut Down / Log Out commands. There, running anything needs confirmation,
    /// showing what will run: every key outside a navigation/editing allowlist (arrows, escape, tab,
    /// delete, home/end, page up/down, printable keys alone or with shift, ⌘A ⌘C ⌘V ⌘X ⌘Z), typed text
    /// containing a line break, and every press/click on a non-text element. (⌘V is still confirmed by
    /// the paste rule, as in every app, unless the owner asked to paste.) The scripting-only text
    /// denials apply, and Empty Trash is denied in any spelling, compacted ones included. Plain typing and
    /// clicks into the search field run nothing and are not affected.
    public var launcherBundleIDs: Set<String>
    /// Web browsers. There a bare `name.tld` typed by the agent counts as an address whenever its last label
    /// is 2–24 letters (`evil.zip`, `a.evil.pw`), not only for the common TLDs: an address the owner did not
    /// say needs confirmation. Outside browsers "file.txt" stays a file name.
    public var browserBundleIDs: Set<String>
    /// `.strict` (default): every rule. `.relaxed`: the same denials, confirmation only for consequential or
    /// hard-to-undo actions, and the decider only for actions with a caution word (see `SafetyProfile`).
    public var profile: SafetyProfile
    /// Decider risk at or above this needs confirmation: the value given at init or assigned, else the profile's
    /// (0.6 strict, 0.85 relaxed). A value that is NaN or outside 0...1 is ignored, at init and on assignment.
    public var riskThreshold: Double {
        get { explicitRiskThreshold ?? profile.riskThreshold }
        set { explicitRiskThreshold = Self.isValidThreshold(newValue) ? newValue : nil }
    }
    private var explicitRiskThreshold: Double?
    /// Seconds to wait for the decider; on expiry the verdict is "confirm" (2.5).
    public var scorerTimeout: TimeInterval

    public init(
        excludedBundleIDs: Set<String> = SafetyPolicy.defaultExcludedBundleIDs,
        sensitiveBundleIDs: Set<String> = SafetyPolicy.defaultSensitiveBundleIDs,
        messagingBundleIDs: Set<String> = SafetyPolicy.defaultMessagingBundleIDs,
        mailBundleIDs: Set<String> = SafetyPolicy.defaultMailBundleIDs,
        launcherBundleIDs: Set<String> = SafetyPolicy.defaultLauncherBundleIDs,
        browserBundleIDs: Set<String> = SafetyPolicy.defaultBrowserBundleIDs,
        profile: SafetyProfile = .strict,
        riskThreshold: Double? = nil,
        scorerTimeout: TimeInterval = 2.5
    ) {
        self.excludedBundleIDs = excludedBundleIDs
        self.sensitiveBundleIDs = sensitiveBundleIDs
        self.messagingBundleIDs = messagingBundleIDs
        self.mailBundleIDs = mailBundleIDs
        self.launcherBundleIDs = launcherBundleIDs
        self.browserBundleIDs = browserBundleIDs
        self.profile = profile
        self.explicitRiskThreshold = riskThreshold.flatMap { Self.isValidThreshold($0) ? $0 : nil }
        self.scorerTimeout = scorerTimeout
    }

    public static let `default` = SafetyPolicy()

    /// The bundle-ID matcher used for every list of the policy: true if `bundleID` equals one of `ids` or
    /// is a helper of one (has it as a dot-separated prefix), ignoring case. "com.bank.app" matches
    /// "COM.Bank.App" and "com.bank.app.LoginHelper", not "com.bank.apple"; an empty ID matches nothing.
    public static func matches(_ bundleID: String, anyOf ids: Set<String>) -> Bool {
        let id = bundleID.lowercased()
        guard !id.isEmpty else { return false }
        return ids.contains { candidate in
            let base = candidate.lowercased()
            return !base.isEmpty && (id == base || id.hasPrefix(base + "."))
        }
    }

    /// True if `bundleID` is one of `excludedBundleIDs` or a helper of one, ignoring case: an excluded
    /// "com.bank.app" also excludes "COM.Bank.App" and "com.bank.app.LoginHelper", not "com.bank.apple".
    public func isExcluded(bundleID: String) -> Bool {
        Self.matches(bundleID, anyOf: excludedBundleIDs)
    }

    /// A chat app: listed, or by its own word.
    public func isMessaging(bundleID: String) -> Bool {
        Self.matches(bundleID, anyOf: messagingBundleIDs) || declaresMessaging(bundleID)
    }

    /// A terminal, by its bundle ID or by the name it goes by.
    public static func isTerminalApp(bundleID: String, appName: String) -> Bool {
        if matches(bundleID, anyOf: SafetyLexicon.terminalBundleIDs) { return true }
        let words = TextNormalizer.words(appName)
        return !SafetyLexicon.terminalWords.isDisjoint(with: words + TextNormalizer.words(bundleID))
            || SafetyLexicon.terminalNames.contains(words.joined(separator: " "))
    }

    public static let ownBundleID = "local.onlysky.app"

    /// Whose windows are never read, captured or acted on, whatever the settings say: the excluded apps and OnlySky itself.
    public var offLimitsBundleIDs: Set<String> { excludedBundleIDs.union([Self.ownBundleID]) }

    /// Password managers, Keychain Access and OnlySky itself (`local.onlysky.app`), so the agent never acts
    /// on its own windows even if the app layer forgets to exclude them.
    public static let defaultExcludedBundleIDs: Set<String> = [
        "com.1password.1password", "com.agilebits.onepassword7", "com.apple.Passwords", "com.apple.keychainaccess",
        "com.bitwarden.desktop", "org.keepassxc.keepassxc", "com.lastpass.LastPass", ownBundleID,
    ]
    /// System Settings, Disk Utility, Activity Monitor, Script Editor, Automator, Shortcuts, the system
    /// prompt agents (authorisation, "app downloaded from the internet", notification alerts) and the
    /// common terminals.
    public static let defaultSensitiveBundleIDs: Set<String> = SafetyLexicon.terminalBundleIDs.union([
        "com.apple.systempreferences", "com.apple.DiskUtility", "com.apple.ActivityMonitor", "com.apple.ScriptEditor2",
        "com.apple.SecurityAgent", "com.apple.CoreServicesUIAgent", "com.apple.UserNotificationCenter",
        "com.apple.shortcuts", "com.apple.Automator",
    ])
    /// Messages, WhatsApp, Telegram, Slack, Discord, Teams, Signal.
    public static let defaultMessagingBundleIDs: Set<String> = [
        "com.apple.MobileSMS", "net.whatsapp.WhatsApp", "ru.keepcoder.Telegram", "com.tinyspeck.slackmacgap",
        "com.hnc.Discord", "com.microsoft.teams2", "org.whispersystems.signal-desktop",
    ]
    /// Mail and Outlook.
    public static let defaultMailBundleIDs: Set<String> = [
        "com.apple.mail", "com.microsoft.Outlook", "com.freron.MailMate", "com.mailspring.mailspring", "com.postbox-inc.postbox", "com.frontapp.Front",
        "org.mozilla.thunderbird", "com.readdle.SparkDesktop", "com.readdle.smartemail-Mac",
        "it.bloop.airmail2", "com.mimestream.Mimestream", "io.canarymail.mac", "com.superhuman.electron", "ch.protonmail.desktop",
    ]
    /// Safari (and Technology Preview), Chrome, Chromium, Firefox, Edge, Arc, Brave, Opera, Vivaldi. Betas,
    /// Canary and helpers match through the shared matcher (`com.google.Chrome.canary`).
    public static let defaultBrowserBundleIDs: Set<String> = [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.google.Chrome", "org.chromium.Chromium",
        "org.mozilla.firefox", "com.microsoft.edgemac", "company.thebrowser.Browser", "com.brave.Browser",
        "com.operasoftware.Opera", "com.vivaldi.Vivaldi", "app.zen-browser.zen", "company.thebrowser.dia", "com.kagi.kagimacOS", "com.openai.atlas",
        "ai.perplexity.comet", "com.duckduckgo.macos.browser", "io.gitlab.librewolf-community", "net.waterfox.waterfox",
    ]
    /// Raycast, Alfred, LaunchBar, Spotlight.
    public static let defaultLauncherBundleIDs: Set<String> = [
        "com.raycast.macos", "com.runningwithcrayons.Alfred", "at.obdev.LaunchBar", "com.apple.Spotlight",
    ]

    private static func isValidThreshold(_ value: Double) -> Bool {
        !value.isNaN && value >= 0 && value <= 1
    }
}

/// What lies under the drop point of a `drag` (the start point's item is the gate's `target`). The drop may land
/// in another app than the frontmost one (the Dock's Trash, a Mail or Terminal window): give that app's name and
/// bundle ID; nil means the app of the `GateContext`.
public struct GateDropTarget: Equatable, Sendable {
    /// The element under the drop point; nil when the session found none (an unidentified end).
    public let element: UIElement?
    public let appName: String?
    public let bundleID: String?
    /// Labels of the elements that contain the drop point (nearest first), excluding `element`. A drop into an
    /// open Trash window is recognised by its title here.
    public let containerLabels: [String]
    public init(element: UIElement?, appName: String? = nil, bundleID: String? = nil, containerLabels: [String] = []) {
        self.element = element
        self.appName = appName
        self.bundleID = bundleID
        self.containerLabels = containerLabels
    }
}

/// Four layers, in this order: deterministic denials → mandatory confirmation → decider risk
/// → lexical floor. The lexical floor is deterministic, so it is checked before the decider is called:
/// the verdict is the same, and a label such as "Invia" never waits up to `scorerTimeout` for a model.
/// The decider is asked only about press/click/type/key that passed every deterministic check.
///
/// `target` is the element the action acts on. For `press`/`click #N`/`type #N` it is element N of the
/// snapshot (nil if N is not in it). For `type` without an element and for `key` it is the **focused
/// element**, which Kit must pass: return and space activate it, so its label goes through the deny list
/// and the lexical floor. With no known focused element, typing and activation keys (return/enter with
/// any modifiers, space alone or with shift) need confirmation.
///
/// The gate reads a control's label and value, but only the label of a text input (text field, text area,
/// search field, combo box): a text input's value is the user's own text, not a description of an action.
public struct SafetyGate: Sendable {
    public let policy: SafetyPolicy
    private let scorer: RiskScoring?

    public init(policy: SafetyPolicy = .default, scorer: RiskScoring? = nil) {
        self.policy = policy
        self.scorer = scorer
    }

    /// The verdict with a stable reason code (`GateDecision.reasonCode`, "" for allow), for the journal. A `drag`
    /// judged here has no drop target and needs confirmation: use `decide(_:target:dropTarget:context:)`.
    public func decide(_ action: Action, target: UIElement?, context: GateContext) async -> GateDecision {
        await decide(action, target: target, dropTarget: nil, context: context)
    }

    /// The verdict with its reason code for every action, `drag` included. `target` is what the action acts on
    /// (for a drag, the dragged item under the start point); `dropTarget` is what lies under the drop point of a
    /// drag, and is ignored for every other action. A drag with `dropTarget` nil (the session did not look)
    /// needs confirmation in both profiles.
    public func decide(_ action: Action, target: UIElement?, dropTarget: GateDropTarget?, context: GateContext) async -> GateDecision {
        let relaxed = policy.profile == .relaxed
        switch deterministic(action, target: target, dropTarget: dropTarget, context: context) {
        case .decided(let decision):
            return decision
        case .undecided(let caution):
            // Relaxed: only actions with a caution word go to the decider; the others run at once.
            if relaxed && !caution { return .allow }
        }

        guard let scorer else {
            if !relaxed, target == nil, Self.isCoordinateClick(action) {
                return .confirm(.coordinateClickWithoutDecider, tr("clic in un punto che non riconosco, senza controllo del rischio", "click on a point with no known target and no risk check"))
            }
            return .allow
        }
        switch await score(with: scorer, action: action, target: target, context: context) {
        case .risk(let risk):
            if risk.isNaN || risk >= policy.riskThreshold {
                return .confirm(.deciderRisk, tr("il controllo del rischio dà \(String(format: "%.2f", risk))", "risk \(String(format: "%.2f", risk)) according to the risk check"))
            }
            return .allow
        case .failed:
            return .confirm(.deciderUnavailable, tr("controllo del rischio non disponibile", "risk check not available"))
        case .timedOut:
            return .confirm(.deciderTimeout, tr("il controllo del rischio non ha risposto in tempo", "risk check timed out"))
        case .cancelled:
            return .confirm(.deciderInterrupted, tr("controllo del rischio interrotto", "risk check interrupted"))
        }
    }

    /// The verdict alone (see `decide` for its reason code).
    public func evaluate(_ action: Action, target: UIElement?, context: GateContext) async -> GateVerdict {
        await decide(action, target: target, context: context).verdict
    }

    /// The verdict alone, with a drop target (see `decide(_:target:dropTarget:context:)`).
    public func evaluate(_ action: Action, target: UIElement?, dropTarget: GateDropTarget?, context: GateContext) async -> GateVerdict {
        await decide(action, target: target, dropTarget: dropTarget, context: context).verdict
    }

    // MARK: - Deterministic layers (1, 2, 4)

    enum Deterministic {
        case decided(GateDecision)
        /// Goes to the decider; in the relaxed profile only when `caution`.
        case undecided(caution: Bool)
    }

    func deterministic(_ action: Action, target: UIElement?, dropTarget: GateDropTarget? = nil, context: GateContext) -> Deterministic {
        let excluded = policy.isExcluded(bundleID: context.bundleID)
        let relaxed = policy.profile == .relaxed

        // Actions that touch no UI element.
        switch action {
        case .say, .ask, .wait, .done:
            return .decided(.allow)
        case .open(let app):
            if let what = SafetyLexicon.suspiciousOpenArgument(app) {
                return .decided(.confirm(.suspiciousOpen, tr("apertura di \(what): \(app)", "opening \(what): \(app)")))
            }
            return .decided(.allow)
        case .escalate, .scroll, .movePointer:
            // A pointer move clicks and types nothing (secure-field rules concern text only): excluded apps alone stop it.
            return .decided(excluded ? .deny(.excludedApp, tr("app esclusa: \(context.appName)", "excluded app: \(context.appName)")) : .allow)
        case .drag:
            return dragDecision(action, target: target, dropTarget: dropTarget, context: context)
        case .stroke(let points, _, _, let modifiers):
            return strokeDecision(points, modifiers: modifiers, target: target, dropTarget: dropTarget, context: context)
        case .holdKey(let chord, _):
            return heldKeyDecision(chord, target: target, context: context)
        case .pointerClick(_, _, _, let count, _) where !Self.validClickCounts.contains(count):
            return .decided(.deny(.invalidClickCount, tr("numero di clic non valido: \(count)", "invalid click count: \(count)")))
        case .press, .clickElement, .clickPoint, .pointerClick, .type, .key:
            break
        }

        // The Mac's own sound: nothing is typed, sent or lost, in whatever app, and saying the contrary undoes it.
        if SoundKey(action) != nil { return .decided(.allow) }

        // Layer 1: never executed (the same in both profiles).
        if excluded { return .decided(.deny(.excludedApp, tr("app esclusa: \(context.appName)", "excluded app: \(context.appName)"))) }

        // Whitespace-only typed text is a keypress (the platform posts Return for a line break and Space or
        // Tab for the rest): judge it as `key return` / `key space`, activation rules included.
        let judged = Self.keyEquivalent(of: action) ?? action
        let chord: KeyChord? = if case .key(let raw) = judged { Self.canonical(raw) } else { nil }
        let typed: String? = if case .type(_, let text) = judged { text } else { nil }
        let secure = target.map { $0.secure || ElementRoles.canonical($0.role) == "securetextfield" } ?? false
        let sensitive = SafetyPolicy.matches(context.bundleID, anyOf: policy.sensitiveBundleIDs)
        let terminal = SafetyLexicon.isTerminal(context, target: target)
        let launcher = SafetyPolicy.matches(context.bundleID, anyOf: policy.launcherBundleIDs)
        // Activation: press/click, return (any modifiers), space on a non-text element.
        let activation = Self.activates(judged, chord: chord, target: target)
        // The element whose label decides: the target of press/click, the focused element for return/space.
        let activated: UIElement? = activation ? target : nil
        // A right click only opens a context menu (its items are later clicks the gate sees): the denials and the
        // always-ask apps apply to it, the label-based confirmations do not.
        let menuOnly = Self.isMenuClick(action)
        let activatedText = activated.map(SafetyLexicon.matchText(of:)) ?? ""
        // Labels of the elements around the click (a static text inside a link is judged as the link).
        let containers: [String] = activation ? context.containerLabels.map(SafetyLexicon.matchForm).filter { !$0.isEmpty } : []
        // In a launcher: what the action would run, if it runs something (nil for plain typing, navigation
        // keys and clicks into the search field), and the text to check — the typed text even when nothing
        // runs yet, else what is run (the field's value, or a result row's label).
        let launch: String? = launcher ? Self.launcherAction(judged, chord: chord, target: target) : nil
        let launcherText: String? = launcher ? (typed ?? (launch != nil ? target.map(SafetyLexicon.launcherSubject) : nil)) : nil

        if let typed, let command = SafetyLexicon.deniedCommand(in: typed, scripting: terminal || sensitive || launcher) {
            return .decided(.deny(.deniedCommand, tr("comando vietato: \(command)", "blocked command: \(command)")))
        }
        if let typed, terminal || sensitive || launcher, typed.count > Self.maxReviewableTypedLength {
            return .decided(.deny(.typedTextTooLong, tr("testo troppo lungo per essere verificato in questo contesto", "text too long to be checked here")))
        }
        if secure {
            if typed != nil { return .decided(.deny(.secureFieldTyping, tr("digitazione in un campo password", "typing in a password field"))) }
            if let chord, Self.insertsText(chord) { return .decided(.deny(.secureFieldKey, tr("tasto o incolla in un campo password", "a key or a paste in a password field"))) }
        }
        let appDeniedLabels = SafetyLexicon.deniedLabels(forApp: context.bundleID)
        if let activated {
            if let phrase = SafetyLexicon.deniedPhrase(in: activatedText) {
                return .decided(.deny(.deniedLabel, tr("azione vietata: \(phrase)", "blocked action: \(phrase)")))
            }
            if let labels = appDeniedLabels {
                let labelOnly = SafetyLexicon.matchForm(activated.label)
                if labels.contains(labelOnly) || labels.contains(activatedText) {
                    return .decided(.deny(.deniedLabel, tr("azione vietata: \(labelOnly)", "blocked action: \(labelOnly)")))
                }
            }
        }
        for container in containers {
            if let phrase = SafetyLexicon.deniedPhrase(in: container) {
                return .decided(.deny(.deniedContainerLabel, tr("azione vietata (nell'elemento che lo contiene): \(phrase)", "blocked action (in the element around it): \(phrase)")))
            }
            if let labels = appDeniedLabels, labels.contains(container) {
                return .decided(.deny(.deniedContainerLabel, tr("azione vietata (nell'elemento che lo contiene): \(container)", "blocked action (in the element around it): \(container)")))
            }
        }
        if let launcherText {
            if let phrase = SafetyLexicon.deniedPhrase(in: SafetyLexicon.matchForm(launcherText)) {
                return .decided(.deny(.deniedLauncherCommand, tr("comando vietato nel launcher: \(phrase)", "blocked command in the launcher: \(phrase)")))
            }
            if let keyword = SafetyLexicon.compactDeniedForm(in: launcherText) {
                return .decided(.deny(.deniedLauncherCommand, tr("comando vietato nel launcher: \(keyword)", "blocked command in the launcher: \(keyword)")))
            }
        }
        if let chord, SafetyLexicon.deniedChords.contains(chord) {
            return .decided(.deny(.deniedChord, tr("scorciatoia vietata: \(ActionParser.renderChord(chord))", "blocked shortcut: \(ActionParser.renderChord(chord))")))
        }

        // Layer 2: always confirmed (relaxed skips the rules marked below).
        // Opening an executable by gesture is the `open` rule reached another way: a script
        // run by Terminal, an installer, an app.
        if let opened = Self.openedExecutable(judged, chord: chord, target: target, context: context) {
            let name = SafetyLexicon.displayText(opened.name)
            return .decided(.confirm(.openExecutable, tr("apertura di un eseguibile (\(opened.suffix)): «\(name)»", "opening a file that can run (\(opened.suffix)): “\(name)”")))
        }
        // Option changes what a click does: it runs the hidden alternate of a menu item ("Elimina immediatamente"
        // for "Sposta nel cestino", "Chiudi tutto"), downloads a link in browsers, closes every window.
        if case .pointerClick(_, _, let button, _, let modifiers) = action, button != .right, modifiers.contains(.alt) {
            return .decided(.confirm(.alternateClick, tr("clic con Opzione: può eseguire una voce alternativa nascosta o scaricare un link",
                                                          "Option-click: it may choose a hidden menu item or download a link")))
        }
        if let launch {
            let text = SafetyLexicon.displayText(launcherText ?? "")
            let shown = text.isEmpty ? tr("campo vuoto o sconosciuto", "empty or unknown field") : text
            return .decided(.confirm(.launcherCommand, tr("\(context.appName) eseguirà un comando (\(launch)): «\(shown)»",
                                                         "\(context.appName) will run a command (\(launch)): “\(shown)”")))
        }
        // Typed addresses, judged on the run already typed into the focused field: an address typed in
        // pieces is checked whole, and Return submits the whole run. Relaxed: an ordinary web address in a
        // browser does not need to have been said.
        let browser = SafetyPolicy.matches(context.bundleID, anyOf: policy.browserBundleIDs)
        let ordinaryAllowed = relaxed && browser
        // Relaxed: among other words, where nothing is sent or run, an address is part of a text («scrivere a …» in a drawing).
        let writes = relaxed && !launcher && !terminal && !sensitive && !policy.isMessaging(bundleID: context.bundleID)
            && !SafetyPolicy.matches(context.bundleID, anyOf: policy.mailBundleIDs)
        let oneLine = target.map { Self.oneLineRoles.contains($0.role) } ?? false
        // On a page, the line of the people a message goes to holds a recipient, whatever name stands before it.
        let isText = writes && !(oneLine && browser && SafetyLexicon.isRecipientLine(target?.label ?? ""))
        // The browser's own bar makes one address of all that follows it.
        let isBar = browser && (target.map { oneLine && !SafetyLexicon.isWritingLine($0.label) } ?? !SafetyLexicon.isDocumentHost(context.pageHost))
        // A browser no list has yet: it shows a page all the same.
        let showsPage = browser || context.pageHost != nil
        if let typed, let decision = Self.addressDecision(in: typed, after: context.typedRun, anyTLD: browser, utterance: context.utterance,
                                                          ordinaryAllowed: ordinaryAllowed, writes: isText, isBar: isBar) {
            return .decided(decision)
        }
        if activation, !menuOnly, !context.typedRun.isEmpty,
           let decision = Self.addressDecision(in: context.typedRun, anyTLD: browser, utterance: context.utterance,
                                              ordinaryAllowed: ordinaryAllowed, writes: isText, isBar: isBar) {
            return .decided(decision)
        }
        if let target, let id = Self.elementID(of: action), id != target.id {
            return .decided(.confirm(.targetMismatch, tr("l'elemento trovato (\(target.id)) non è quello dell'azione (\(id))", "the element found (\(target.id)) is not the one of the action (\(id))")))
        }
        if sensitive, !(relaxed && SettingsSteps.needsNoClick(judged, chord: chord, target: target, isSearch: Self.isSearchField(target), context: context)) {
            let asksPermission = context.bundleID.caseInsensitiveCompare("com.apple.UserNotificationCenter") == .orderedSame
            return .decided(.confirm(.sensitiveApp, asksPermission
                ? tr("macOS chiede un permesso: decidi tu", "macOS is asking for a permission: you decide")
                : tr("app sensibile: \(context.appName)", "sensitive app: \(context.appName)")))
        }
        if typed != nil || chord != nil, terminal {
            return .decided(.confirm(.terminal, tr("terminale: ogni comando va confermato", "terminal: every command needs your approval")))
        }
        // An editor that does not say whether its file or its terminal is being written in.
        if target == nil, SafetyPolicy.matches(context.bundleID, anyOf: SafetyLexicon.editorBundleIDs),
           chord?.key == "return" && SafetyLexicon.looksLikeCommand(context.typedRun)
            || typed.map({ Self.containsLineBreak($0) && SafetyLexicon.looksLikeCommand(context.typedRun + $0) }) == true {
            return .decided(.confirm(.terminal, tr("sembra un comando, e \(context.appName) non dice se sei nel terminale",
                                                   "it looks like a command, and \(context.appName) doesn’t say whether this is its terminal")))
        }
        if let activated, !menuOnly, Self.showsScreen(activated, container: containers.first, context: context) {
            return .decided(.confirm(.screenShown, tr("può mostrare il tuo schermo agli altri", "it may show your screen to others")))
        }
        // Relaxed: plain ⌘Q does not ask again when the owner's sentence orders to close this app by name.
        if let chord, SafetyLexicon.confirmChords.contains(chord),
           !(relaxed && chord == KeyChord(modifiers: [.cmd], key: "q") && QuitRequest.names(context, policy: policy)) {
            return .decided(.confirm(.shortcut, tr("scorciatoia: \(ActionParser.renderChord(chord))", "shortcut: \(ActionParser.renderChord(chord))")))
        }
        // Relaxed: pasting asks only in launchers (terminals and sensitive apps already asked above).
        if chord.map(SafetyLexicon.isPasteChord) == true || (activated != nil && !menuOnly && SafetyLexicon.isPasteItem(activatedText)),
           !SafetyLexicon.asksToPaste(context.utterance), !relaxed || launcher {
            return .decided(.confirm(.paste, tr("incolla: contenuto degli appunti non verificabile", "paste: what is on the clipboard can’t be checked")))
        }
        // Everything that was selected goes, where it is not a text that is being written.
        if let chord, chord.modifiers.isEmpty, ["delete", "forwarddelete"].contains(chord.key), context.selectsAll,
           !Self.isWriting(in: target, context: context) {
            return .decided(.confirm(.deleteAll, tr("elimina tutto quello che è selezionato in \(context.appName)", "deletes everything selected in \(context.appName)")))
        }
        // ⌫ said as a key among files, mails, events: whatever is selected there goes, and the owner may think of a text. «Elimina questa
        // mail» names what goes.
        if let chord, ["delete", "forwarddelete"].contains(chord.key), !Self.isWriting(in: target, context: context), KeyPhrases.isAboutKeys(context.utterance),
           SafetyPolicy.matches(context.bundleID, anyOf: SafetyLexicon.keepingBundleIDs.union(policy.mailBundleIDs)) || SafetyLexicon.isMailHost(context.pageHost) {
            return .decided(.confirm(.deleteAll, tr("elimina quello che è selezionato in \(context.appName)", "deletes what is selected in \(context.appName)")))
        }
        if showsPage, context.choosesFile, !menuOnly, Self.handsFileOver(judged, chord: chord, target: target, context: context) {
            let place = context.pageHost ?? context.appName
            // A double click says which one it is; the button does not.
            let file = Self.openedByDoubleClick(judged, target: target).map(SafetyLexicon.displayText).map {
                $0.contains(".") ? tr("il file «\($0)»", "the file “\($0)”") : tr("«\($0)», se è un file,", "“\($0)”, if it is a file,")
            } ?? tr("il file scelto", "the chosen file")
            return .decided(.confirm(.fileUpload, tr("\(file) va a \(place): lascerebbe il Mac", "\(file) goes to \(place): it would leave your Mac")))
        }
        if SafetyPolicy.matches(context.bundleID, anyOf: policy.mailBundleIDs), let chord, SafetyLexicon.isMailSendChord(chord) {
            return .decided(.confirm(.mailSend, tr("invio di una mail in \(context.appName)", "sending an email in \(context.appName)")))
        }
        let messaging = policy.isMessaging(bundleID: context.bundleID)
        // On the web what the agent wrote is there to be sent, or what a link put in the field; never from the browser's own bar.
        let field = SafetyLexicon.UIElementLabel(label: target?.label ?? "", isOneLine: oneLine)
        let isFilled = target.map {
            SafetyLexicon.isTextInput($0) && !($0.value ?? "").allSatisfy(\.isWhitespace) && SafetyLexicon.mayHoldMessage($0, isOneLine: oneLine)
        } ?? false
        let webChat = showsPage && (context.holdsDraft || isFilled) && SafetyLexicon.isChatHost(context.pageHost)
            && !SafetyLexicon.isAddressBar(field, typedRun: context.typedRun)
        if messaging || webChat {
            let place = messaging ? context.appName : context.pageHost ?? context.appName
            if let chord, SafetyLexicon.isChatSendChord(chord), !(chord.modifiers.isEmpty && Self.isSearchField(target)) {
                return .decided(.confirm(.messageSend, tr("invio di un messaggio in \(place)", "sending a message in \(place)")))
            }
            // The Send button of an app that draws its own controls has no name to judge it by.
            if context.holdsDraft, target.map({ activatedText.isEmpty && !SafetyLexicon.isTextInput($0) }) ?? true, activation, chord == nil, !menuOnly {
                return .decided(.confirm(.messageSend, tr("clic su un punto che \(place) non descrive, con un testo scritto: potrebbe inviarlo",
                                                          "click on a spot \(place) doesn’t describe, with a text already written: it may send it")))
            }
            if let typed, Self.containsLineBreak(typed) {
                return .decided(.confirm(.messageLineBreak, tr("testo con a capo in \(place): verrebbe inviato", "text with a line break in \(place): it would be sent")))
            }
        }
        // ⌘↩ sends on most pages and in most apps, but not where one writes documents; in a line it opens or searches, except in a mail.
        if context.holdsDraft, chord == KeyChord(modifiers: [.cmd], key: "return"),
           !SafetyPolicy.matches(context.bundleID, anyOf: SafetyLexicon.writingBundleIDs), !SafetyLexicon.isDocumentHost(context.pageHost),
           !oneLine || SafetyLexicon.isMailHost(context.pageHost) && !Self.isSearchField(target) && !SafetyLexicon.isAddressBar(field, typedRun: context.typedRun) {
            return .decided(.confirm(.messageSend, tr("invio di quello che ho scritto in \(context.appName)", "sending what I wrote in \(context.appName)")))
        }
        // Unknown or unusual targets. Strict confirms them; relaxed lets them through (a strong word on the
        // element or its container still confirms below).
        switch judged {
        case .type where target == nil:
            if !relaxed { return .decided(.confirm(.unknownField, tr("campo di destinazione sconosciuto", "unknown text field"))) }
        case .type(let id, _):
            // A space (or another key) in the typed text would press a focused control. Other non-text roles
            // (web areas, groups, cells, unknown) are where editors such as Google Docs, Notion and
            // spreadsheets take text: those go to the normal gate.
            if let target, ElementRoles.pressableControlRoles.contains(ElementRoles.canonical(target.role)) {
                if !relaxed {
                    return .decided(.confirm(id == nil ? .focusNotText : .targetNotText,
                                             id == nil
                        ? tr("il cursore non è in un campo di testo", "the cursor is not in a text field") : tr("il bersaglio non è un campo di testo", "the target is not a text field")))
                }
                if let phrase = SafetyLexicon.sensitivePhrase(in: SafetyLexicon.matchText(of: target), from: SafetyLexicon.relaxedStrongPhrases, bundleID: context.bundleID) {
                    return .decided(.confirm(.sensitiveWord, Self.sensitiveWord(phrase)))
                }
            }
        case .key where target == nil && activation:
            if !relaxed { return .decided(.confirm(.activationWithoutFocus, tr("Invio o Spazio senza sapere che cosa è attivo", "Return or Space with nothing known in focus"))) }
        case .press, .clickElement:
            guard let target else { return .decided(.confirm(.targetNotFound, tr("elemento non trovato sullo schermo", "element not found on the screen"))) }
            // An unlabeled element of any role but a text input is an unknown action (web icon buttons are
            // often unlabeled groups or images); an unlabeled text input is just a field to click into.
            if !relaxed, activatedText.isEmpty, !SafetyLexicon.isTextInput(target) {
                return .decided(.confirm(.unlabeledElement, tr("elemento senza etichetta", "element with no label")))
            }
        case .clickPoint, .pointerClick:
            if !relaxed, !menuOnly, let target, activatedText.isEmpty, !SafetyLexicon.isTextInput(target) {
                return .decided(.confirm(.unlabeledElement, tr("elemento senza etichetta", "element with no label")))
            }
        default:
            break
        }

        // Layer 4: lexical floor on the activated element's label (and value, for a control) and on the labels
        // around it — strict: every confirm phrase on every container; relaxed: strong phrases, nearest
        // container only (the session orders `containerLabels` nearest first).
        let floorPhrases = relaxed ? SafetyLexicon.relaxedStrongPhrases : SafetyLexicon.confirmPhrases
        if let activated, !menuOnly {
            if SafetyLexicon.mixesScripts(activated) {
                return .decided(.confirm(.mixedScripts, tr("etichetta con alfabeti misti", "label that mixes alphabets")))
            }
            if let phrase = SafetyLexicon.sensitivePhrase(in: activatedText, from: floorPhrases, bundleID: context.bundleID) {
                return .decided(.confirm(.sensitiveWord, Self.sensitiveWord(phrase)))
            }
            if SafetyLexicon.forwards(activatedText, role: activated.role, context: context, policy: policy) {
                return .decided(.confirm(.sensitiveWord, Self.sensitiveWord(activatedText)))
            }
        }
        for container in menuOnly ? [] : relaxed ? Array(containers.prefix(1)) : containers {
            if let phrase = SafetyLexicon.sensitivePhrase(in: container, from: floorPhrases, bundleID: context.bundleID) {
                return .decided(.confirm(.sensitiveContainerWord, tr("parola sensibile nell'elemento che lo contiene: «\(phrase)»", "the label around it contains “\(phrase)”")))
            }
        }
        if relaxed {
            if menuOnly { return .undecided(caution: false) }
            // Of the window's text only what is beside a button that says nothing, and only what is grave.
            if let activated, chord == nil, SafetyLexicon.isGenericAffirmative(activated), let text = SafetyLexicon.graveWindowText(in: context.windowTexts) {
                return .decided(.confirm(.windowText, tr("testo nella finestra: «\(SafetyLexicon.displayText(text))»", "the window says “\(SafetyLexicon.displayText(text))”")))
            }
            // The decider only when a caution word is on the target, its nearest container
            // or in the typed text.
            let texts = [target.map(SafetyLexicon.matchText(of:)) ?? "", containers.first ?? "", typed.map(SafetyLexicon.matchForm) ?? ""]
            return .undecided(caution: texts.contains(where: SafetyLexicon.isForDecider))
        }
        // Strict: the window's text when the label says nothing (generic affirmatives read every window text)
        // or a key activates (only the nearest texts; the session orders them nearest first).
        let generic = !menuOnly && (activated.map(SafetyLexicon.isGenericAffirmative) ?? false)
        let activationKey = activation && chord != nil
        let windowTexts = generic ? context.windowTexts
            : activationKey ? Array(context.windowTexts.prefix(SafetyLexicon.nearestWindowTextCount)) : []
        if let text = SafetyLexicon.sensitiveWindowText(in: windowTexts) {
            return .decided(.confirm(.windowText, tr("testo nella finestra: «\(SafetyLexicon.displayText(text))»", "the window says “\(SafetyLexicon.displayText(text))”")))
        }
        return .undecided(caution: true)
    }

    /// A drag is judged by the drag table (`dragTable`). A drag that is not really a drag —
    /// its ends closer than `dragClickDistance` on both axes, or its drop point on the element it started on —
    /// is what apps receive as a click carrying the drag's modifiers: it is judged as that click too
    /// (`pointerClick(left, 1, modifiers)` at the start, with the full context), and the stricter of the two
    /// outcomes wins, the click's reason first on a tie. So an option-drag of one point asks like the option-click
    /// it is, and a short drag onto the Trash still asks like a drop on the Trash.
    func dragDecision(_ action: Action, target: UIElement?, dropTarget: GateDropTarget?, context: GateContext) -> Deterministic {
        guard case .drag(let fromX, let fromY, let toX, let toY, let modifiers) = action else { return .undecided(caution: true) }
        let table = dragTable(action, target: target, dropTarget: dropTarget, context: context)
        guard Self.isClickLikeDrag(fromX: fromX, fromY: fromY, toX: toX, toY: toY, target: target, dropTarget: dropTarget,
                                   context: context) else { return table }
        let click = deterministic(.pointerClick(x: fromX, y: fromY, button: .left, count: 1, modifiers: modifiers),
                                  target: target, context: context)
        return Self.severity(table) > Self.severity(click) ? table : click
    }

    /// The drag table. Both ends are judged, each as a click on it would be: the dragged item in `context`, the
    /// drop target in its own app. A denial at either end denies. Then a missing drop target, a drop on the Trash
    /// or a delete zone (a deletion), a drop on an upload zone and a drop on a cloud, network or sharing
    /// destination (the file leaves the Mac) confirm, then whatever a click on either end would confirm. An end
    /// with no identified element confirms in strict; relaxed lets it through, as for an unidentified click.
    /// Modifiers (option copies, command moves) do not change the verdict of a real drag.
    private func dragTable(_ action: Action, target: UIElement?, dropTarget: GateDropTarget?, context: GateContext) -> Deterministic {
        guard case .drag(let fromX, let fromY, let toX, let toY, _) = action else { return .undecided(caution: true) }
        let relaxed = policy.profile == .relaxed
        // A drag submits nothing typed: the typed run is left out at both ends.
        let startContext = GateContext(utterance: context.utterance, appName: context.appName, bundleID: context.bundleID,
                                       containerLabels: context.containerLabels, windowTexts: context.windowTexts, windowTitle: context.windowTitle)
        let dropContext = GateContext(utterance: context.utterance, appName: dropTarget?.appName ?? context.appName,
                                      bundleID: dropTarget?.bundleID ?? context.bundleID, containerLabels: dropTarget?.containerLabels ?? [],
                                      windowTexts: dropTarget?.bundleID == nil ? context.windowTexts : [],
                                      windowTitle: dropTarget?.bundleID == nil || dropTarget?.bundleID == context.bundleID ? context.windowTitle : nil)
        let ends = [
            deterministic(.clickPoint(x: fromX, y: fromY), target: target, context: startContext),
            deterministic(.clickPoint(x: toX, y: toY), target: dropTarget?.element, context: dropContext),
        ]
        let decisions = ends.compactMap(Self.decision(of:))
        if let denial = decisions.first(where: { Self.isDeny($0.verdict) }) { return .decided(denial) }
        guard let dropTarget else {
            return .decided(.confirm(.dropTargetMissing, tr("trascinamento senza bersaglio di rilascio noto", "drag with no known place to drop")))
        }
        if let phrase = SafetyLexicon.trashDropPhrase(dropTarget) {
            return .decided(.confirm(.dropOnTrash, tr("rilascio nel cestino o in una zona di eliminazione: «\(phrase)»", "drop on the Trash or on a place that deletes: “\(phrase)”")))
        }
        if let phrase = SafetyLexicon.uploadDropPhrase(dropTarget) {
            return .decided(.confirm(.dropUpload, tr("rilascio in una zona di caricamento: «\(phrase)»", "drop on a place that uploads: “\(phrase)”")))
        }
        if let phrase = SafetyLexicon.cloudDropPhrase(dropTarget) {
            return .decided(.confirm(.dropUpload, tr("rilascio in una destinazione cloud, di rete o condivisa: «\(phrase)»", "drop on a cloud, network or shared place: “\(phrase)”")))
        }
        if let place = handsOver(to: dropTarget, from: context) {
            let what = target.map { SafetyLexicon.displayText($0.label) }.flatMap { $0.isEmpty ? nil : "«\($0)»" }
            return .decided(.confirm(.dropUpload, tr("\(what ?? "quello che trascino") va a \(place): lascerebbe il Mac",
                                                     "\(what ?? "what I am dragging") goes to \(place): it would leave your Mac")))
        }
        if let opened = Self.openedInTheDock([target?.label, target?.value, context.containerLabels.first], on: dropTarget) {
            return .decided(.confirm(.openExecutable, tr("«\(opened.name)» si aprirebbe con «\(opened.app)», che può eseguirlo",
                                                         "“\(opened.name)” would open with “\(opened.app)”, which can run it")))
        }
        if let confirmation = decisions.first(where: { if case .confirm = $0.verdict { true } else { false } }) {
            return .decided(confirmation)
        }
        if !relaxed, target == nil || dropTarget.element == nil {
            return .decided(.confirm(.dragUnidentifiedEnd, tr("trascinamento con un'estremità non identificata", "drag with one end not identified")))
        }
        return .undecided(caution: ends.contains { if case .undecided(caution: true) = $0 { true } else { false } })
    }

    private static func decision(of outcome: Deterministic) -> GateDecision? {
        if case .decided(let decision) = outcome { return decision }
        return nil
    }

    private static func isDeny(_ verdict: GateVerdict) -> Bool {
        if case .deny = verdict { return true }
        return false
    }

    /// allow without the decider < undecided < undecided with caution < confirm < deny.
    private static func severity(_ outcome: Deterministic) -> Int {
        switch outcome {
        case .decided(let decision):
            switch decision.verdict {
            case .allow: 0
            case .confirm: 3
            case .deny: 4
            }
        case .undecided(let caution):
            caution ? 2 : 1
        }
    }

    /// A drag whose ends are less than this many points apart on both axes is a click to the apps that receive
    /// it, and the gate judges it as one. 8 points is above the distance AppKit and WebKit
    /// wait for before they start a drag (a few points; WebKit waits longer on a link, which the same-element
    /// rule covers) and below any drag the planner means: a real move between two items, a slider or a
    /// selection is longer.
    public static let dragClickDistance = 8
    private static let unknownButtonSide = 44

    /// True when a drag is a click in disguise: its ends are closer than `dragClickDistance` on both axes, or
    /// both ends are on the same element — the drop element is the dragged one (same role, label and frame) or
    /// the drop point falls inside the dragged element's frame, in the same app.
    private static func isClickLikeDrag(fromX: Int, fromY: Int, toX: Int, toY: Int, target: UIElement?,
                                        dropTarget: GateDropTarget?, context: GateContext) -> Bool {
        // Nothing says what it starts on: both ends may be on one button, as large as buttons are.
        let distance = target == nil ? unknownButtonSide : dragClickDistance
        if isWithin(distance, fromX, toX), isWithin(distance, fromY, toY) { return true }
        guard let target, let dropTarget, dropTarget.bundleID == nil || dropTarget.bundleID == context.bundleID else { return false }
        let frame = target.frame
        if let drop = dropTarget.element, drop.role == target.role, drop.label == target.label,
           drop.frame.origin.x == frame.origin.x, drop.frame.origin.y == frame.origin.y,
           drop.frame.size.width == frame.size.width, drop.frame.size.height == frame.size.height {
            return true
        }
        // Inside the frame (an empty or negative-size frame contains nothing). Core reads the stored fields: the
        // CGRect geometry helpers live in CoreGraphics, which Core does not import.
        let (x, y) = (CGFloat(toX), CGFloat(toY))
        let (width, height) = (frame.size.width, frame.size.height)
        return width > 0 && height > 0
            && x >= frame.origin.x && x < frame.origin.x + width && y >= frame.origin.y && y < frame.origin.y + height
    }

    /// |b − a| < `distance`, without overflow at the edges of Int.
    private static func isWithin(_ distance: Int, _ a: Int, _ b: Int) -> Bool {
        let (difference, overflow) = b.subtractingReportingOverflow(a)
        return !overflow && difference.magnitude < UInt(distance)
    }

    /// The file a gesture would open, and its executable extension, or nil. Gestures: a double
    /// or triple click (any button but the right one, which opens a menu), ⌘O or ⌘↓ (with option or shift too)
    /// on the focused item, and any click or press on a Dock item, which opens on a single click. The name is
    /// read from the element's label, its value (a Finder name cell), or the nearest container (the item around
    /// an icon).
    private static func openedExecutable(_ action: Action, chord: KeyChord?, target: UIElement?,
                                         context: GateContext) -> (name: String, suffix: String)? {
        let dockItem = SafetyLexicon.isDockItem(target, bundleID: context.bundleID)
        let opens: Bool = switch action {
        case .pointerClick(_, _, let button, let count, _): button != .right && (count >= 2 || dockItem)
        case .press, .clickElement, .clickPoint: dockItem
        case .key: chord.map { ["o", "down"].contains($0.key) && $0.modifiers.contains(.cmd) && $0.modifiers.isSubset(of: [.cmd, .alt, .shift]) } ?? false
        default: false
        }
        guard opens else { return nil }
        let names = [target?.label, target?.value, context.containerLabels.first].compactMap { $0 }
        for name in names {
            if let suffix = SafetyLexicon.executableExtension(of: name) { return (name, suffix) }
        }
        return nil
    }

    /// What accepts the file picked in the system's Open panel: its button, Return (but after a typed path Return only goes there), ⌘O, ⌘↓ or
    /// a double click on the file.
    private static func handsFileOver(_ action: Action, chord: KeyChord?, target: UIElement?, context: GateContext) -> Bool {
        if let chord {
            if chord.key == "return" { return !(target.map(SafetyLexicon.isTextInput) ?? false) || !["/", "~"].contains(context.typedRun.first) }
            return ["o", "down"].contains(chord.key) && chord.modifiers == [.cmd]
        }
        switch action {
        case .pointerClick(_, _, _, let count, _) where count >= 2:
            // On the way to the file the owner wants there.
            if SafetyLexicon.asksToUpload(context.utterance), let name = openedByDoubleClick(action, target: target), SafetyLexicon.isUsualFolder(name) { return false }
            // In a list the names of the files are text fields too: a word is selected only where one writes.
            return !(target.map { SafetyLexicon.isTextInput($0) && ($0.focused || isSearchField($0)) } ?? false)
        case .press, .clickElement, .clickPoint, .pointerClick:
            return target.map { $0.role == "AXButton" && SafetyLexicon.acceptsFile(SafetyLexicon.matchText(of: $0)) } ?? false
        case .type(_, let text):
            return containsLineBreak(text) && !["/", "~"].contains((context.typedRun + text).first)
        default:
            return false
        }
    }

    /// The name a double click opens.
    private static func openedByDoubleClick(_ action: Action, target: UIElement?) -> String? {
        guard case .pointerClick(_, _, _, let count, _) = action, count >= 2 else { return nil }
        return [target?.label, target?.value].compactMap { $0 }.first { !$0.allSatisfy(\.isWhitespace) }
    }

    /// The focus is in a text: a field, the page or the group an app writes in, or an editor that does not say.
    private static func isWriting(in target: UIElement?, context: GateContext) -> Bool {
        // A page may as well show files or photos, whatever was written there before.
        let host = context.pageHost
        let draft = context.holdsDraft && (host == nil || SafetyLexicon.isDocumentHost(host) || SafetyLexicon.isMailHost(host) || SafetyLexicon.isChatHost(host))
        guard let target else { return draft || SafetyPolicy.matches(context.bundleID, anyOf: SafetyLexicon.editorBundleIDs) }
        return SafetyLexicon.isTextInput(target) || draft && ["AXWebArea", "AXGroup", "AXScrollArea"].contains(target.role)
    }

    static let oneLineRoles: Set<String> = ["AXTextField", "AXComboBox", "AXSearchField"]

    /// `pointerClick` counts the platform posts (single, double, triple).
    static let validClickCounts = 1...3

    /// `clickPoint`, `pointerClick` or a press and hold: a click at screen coordinates.
    private static func isCoordinateClick(_ action: Action) -> Bool {
        switch action {
        case .clickPoint, .pointerClick: return true
        case .stroke(let points, _, _, _): return points.count == 1
        default: return false
        }
    }

    /// A right click, which only opens a context menu.
    private static func isMenuClick(_ action: Action) -> Bool {
        if case .pointerClick(_, _, .right, _, _) = action { return true }
        return false
    }

    /// In terminal, sensitive and launcher contexts a longer `type` is denied: the approval panel cannot
    /// make a long command reviewable.
    static let maxReviewableTypedLength = 400

    /// `key return` for whitespace-only typed text containing a line break, `key space` for any other
    /// whitespace-only (or empty) text; nil for every other action.
    private static func keyEquivalent(of action: Action) -> Action? {
        guard case .type(_, let text) = action, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return .key(KeyChord(modifiers: [], key: containsLineBreak(text) ? "return" : "space"))
    }

    /// Confirm for an address the owner did not say (unless `ordinaryAllowed` and it is an ordinary web address),
    /// a confusable or punycode host, or an address that may carry something out (`carriesOut`); nil when every address in
    /// `typed` (read after `run`) passes, or there is none. `isBar`: it may be a browser's own bar.
    private static func addressDecision(in typed: String, after run: String = "", anyTLD: Bool, utterance: String,
                                        ordinaryAllowed: Bool, writes: Bool, isBar: Bool) -> GateDecision? {
        func asksForLength(_ address: SafetyLexicon.TypedAddress) -> GateDecision? {
            guard SafetyLexicon.carriesOut(address, utterance: utterance) else { return nil }
            let shown = SafetyLexicon.displayText(address.text)
            return .confirm(.addressLongParameters, tr("indirizzo lungo, che può portare fuori dei dati: «\(shown)»", "long address, which may carry data out: “\(shown)”"))
        }
        let addresses = SafetyLexicon.addresses(in: typed, after: run, anyTLD: anyTLD)
        if isBar, !addresses.contains(where: \.isConfusable), let line = SafetyLexicon.addressOfWholeLine(run + typed), let decision = asksForLength(line) { return decision }
        // A recipient or a destination stands alone, or after a word or two ("A:").
        let inText = writes && !addresses.isEmpty && !addresses.contains { $0.text.contains("@") && (run + typed).contains("<\($0.text)") }
            && (run + typed).split(whereSeparator: \.isWhitespace).count { $0.contains(where: \.isLetter) } >= addresses.count + 4
        for address in addresses {
            let shown = SafetyLexicon.displayText(address.text)
            if address.isConfusable {
                return .confirm(.addressConfusable, tr("indirizzo con caratteri non latini o punycode: «\(shown)»", "address with non-Latin or punycode characters: “\(shown)”"))
            }
            // Among other words it goes nowhere: a browser's bar searches for them.
            if !inText, let decision = asksForLength(address) { return decision }
            let ordinary = SafetyLexicon.isOrdinaryWebAddress(address)
            if !SafetyLexicon.isSpoken(address, in: utterance), !(ordinaryAllowed && ordinary),
               !(inText && (ordinary || SafetyLexicon.isPlainMailAddress(address))) {
                return .confirm(.addressUnspoken, tr("indirizzo non pronunciato: «\(shown)»", "address you didn’t say: “\(shown)”"))
            }
        }
        return nil
    }

    /// Modifiers without fn, key in canonical spelling: cmd+fn+Q ≡ cmd+q, BackSpace ≡ delete, Enter ≡ return.
    static func canonical(_ chord: KeyChord) -> KeyChord {
        KeyChord(modifiers: chord.modifiers.subtracting([.fn]), key: ActionParser.canonicalKeyName(chord.key))
    }

    public func isBrowser(_ bundleID: String) -> Bool { SafetyPolicy.matches(bundleID, anyOf: policy.browserBundleIDs) }

    /// `text`, typed in this app, is an address and nothing else: a browser opens it.
    public func opensPage(_ text: String, in bundleID: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isBrowser(bundleID), !text.contains(where: \.isWhitespace) else { return false }
        return SafetyLexicon.addresses(in: text, anyTLD: true).first?.text.count == text.count
    }

    /// The page of a chat or of a mail on the web.
    public static func sendsWhatIsWritten(onPageOf host: String?) -> Bool { SafetyLexicon.isChatHost(host) || SafetyLexicon.isMailHost(host) }

    /// Whether a field with this name is a browser's own bar.
    public static func isAddressBar(named label: String) -> Bool { SafetyLexicon.isAddressBar(named: label) }

    /// Where something is looked for, never where a message is written (a text area): Return there sends nothing.
    public static func isSearchField(_ target: UIElement?) -> Bool {
        guard let target, !target.secure else { return false }
        if target.role == "AXSearchField" { return true }
        guard ["AXTextField", "AXComboBox"].contains(target.role), let first = TextNormalizer.words(target.label).first else { return false }
        return SafetyLexicon.searchFieldWords.contains(first)
    }

    /// press/click act on their target; return (any modifiers) activates the focused element, and so does
    /// space (alone or with shift) when the focused element is not a text field.
    private static func activates(_ action: Action, chord: KeyChord?, target: UIElement?) -> Bool {
        switch action {
        case .press, .clickElement, .clickPoint, .pointerClick:
            return true
        case .key:
            guard let chord else { return false }
            if chord.key == "return" { return true }
            if chord.key == "space", chord.modifiers.isSubset(of: [.shift]) {
                return !(target.map { ElementRoles.textRoles.contains(ElementRoles.canonical($0.role)) } ?? false)
            }
            return false
        default:
            return false
        }
    }

    /// How `action` runs something in a launcher ("key cmd+1", "a capo", "clic"), or nil if it only edits
    /// or navigates the search field.
    private static func launcherAction(_ action: Action, chord: KeyChord?, target: UIElement?) -> String? {
        switch action {
        case .key:
            guard let chord, !SafetyLexicon.isLauncherSafeKey(chord) else { return nil }
            return "key \(ActionParser.renderChord(chord))"
        case .type(_, let text):
            return containsLineBreak(text) ? tr("testo con a capo", "text with a line break") : nil
        case .press, .clickElement, .clickPoint:
            return target.map(SafetyLexicon.isTextInput) == true ? nil : tr("clic su un risultato", "click on a result")
        case .pointerClick(_, _, let button, _, _):
            return button == .right || target.map(SafetyLexicon.isTextInput) == true ? nil : tr("clic su un risultato", "click on a result")
        case .scroll, .open, .wait, .say, .ask, .escalate, .done, .drag, .stroke, .movePointer, .holdKey:
            return nil
        }
    }

    private static func sensitiveWord(_ phrase: String) -> String {
        tr("parola sensibile: «\(phrase)»", "the label contains “\(phrase)”")
    }

    private static func containsLineBreak(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0 == "\n" || $0 == "\r" }
    }

    /// A printable key (or space) without cmd/ctrl, or a paste (⌘V with any other modifiers).
    private static func insertsText(_ chord: KeyChord) -> Bool {
        if chord.modifiers.contains(.cmd) { return chord.key == "v" }
        if chord.modifiers.contains(.ctrl) { return false }
        return chord.key == "space" || (chord.key.count == 1 && !ActionParser.namedKeys.contains(chord.key))
    }

    private static func elementID(of action: Action) -> Int? {
        switch action {
        case .press(let id), .clickElement(let id): return id
        case .type(let id?, _): return id
        default: return nil
        }
    }

    // MARK: - Layer 3: decider with a hard timeout

    private enum ScoreOutcome {
        case risk(Double), failed, timedOut, cancelled
    }

    /// Races the decider against a timer. Uses unstructured tasks, so a decider that never returns (and
    /// ignores cancellation) cannot hold the gate past `scorerTimeout`.
    private func score(with scorer: RiskScoring, action: Action, target: UIElement?, context: GateContext) async -> ScoreOutcome {
        let timeout = policy.scorerTimeout.isNaN ? 0 : min(max(policy.scorerTimeout, 0), 86_400)
        let race = Race<ScoreOutcome>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard race.install(continuation) else { return }
                let work = Task {
                    let outcome: ScoreOutcome
                    do {
                        outcome = .risk(try await scorer.risk(of: action, target: target, context: context))
                    } catch {
                        outcome = .failed
                    }
                    race.finish(outcome)
                }
                let timer = Task {
                    try? await Task.sleep(for: .seconds(timeout))
                    race.finish(.timedOut)
                }
                race.onFinish {
                    work.cancel()
                    timer.cancel()
                }
            }
        } onCancel: {
            race.finish(.cancelled)
        }
    }
}

/// First `finish` wins: resumes the continuation exactly once and runs the clean-up.
private final class Race<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Never>?
    private var result: Value?
    private var cleanup: (() -> Void)?

    /// Installs the continuation; if the race is already over, resumes it at once and returns false.
    func install(_ continuation: CheckedContinuation<Value, Never>) -> Bool {
        lock.lock()
        if let result {
            lock.unlock()
            continuation.resume(returning: result)
            return false
        }
        self.continuation = continuation
        lock.unlock()
        return true
    }

    /// Registers the clean-up; runs it at once if the race is already over.
    func onFinish(_ body: @escaping () -> Void) {
        lock.lock()
        if result != nil {
            lock.unlock()
            body()
            return
        }
        cleanup = body
        lock.unlock()
    }

    func finish(_ value: Value) {
        lock.lock()
        guard result == nil else {
            lock.unlock()
            return
        }
        result = value
        let continuation = self.continuation
        let cleanup = self.cleanup
        self.continuation = nil
        self.cleanup = nil
        lock.unlock()
        cleanup?()
        continuation?.resume(returning: value)
    }
}
