// OnlySkyApp — the menu-bar item and its short menu:
//   1. one state line (the mode only when it is dry-run);
//   2. one problem line, only when something needs the owner (`StatusMenuLines.problem`);
//   3. the typed-command field;
//   4. «Ascolto continuo» ✓, with «tocco breve di ⌥ destro» (the configured talk key) under it;
//      and «Ascolta solo me» ✓ once the owner's voice is learned; and «Lavagna» ✓, the live board;
//   5. «Ferma tutto», enabled only while something runs or listening is on, with «Esc Esc» under it;
//   6. «Ultima risposta…», only when there is one;
//   7. the two modes; 8. «Spesa»; 9. «Impostazioni…», «Altro» (permissions and voice, the journal), quit.
//
// Opening the menu does not change the frontmost app, so excluding OnlySky does not protect it. Every
// opening, every action (the ones in «Altro» too) and the command field's Return are checked with
// `SelfInputGuard` (via `UserInput`): OnlySky's own synthetic input (marker or own pid) is refused, and the
// guarded actions (`StatusMenuAction.sensitivity`) also refuse when no event can be read. A refused opening
// closes the menu at once and disables every action until it has closed. A refused Return leaves a hint
// under the field.
//
// The mode items show the RUNNING session's mode (`ModeDisplay`); a requested mode that is not running yet
// is shown as pending («Agisci — attivo al termine del task in background»).
//
// «Spesa»: this month's API spend against the monthly cap (`SpendPresentation`), read again when the menu
// opens and after every turn; hidden when the session keeps no ledger.
//
// The icon is OnlySky's cloud (`StatusIcon`), repeated beside the state line; the rows that are views are in
// `MenuViews.swift`.
import AppKit
import OnlySkyAppCore
import OnlySkyContract
import OnlySkyKit

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    struct Snapshot: Equatable {
        var state: SessionState = .idle
        var mode = ModeDisplay(running: nil, desired: .dryRun, waitingForBackgroundTask: false)
        /// The talk key's event tap runs (Accessibility granted).
        var listening = false
        var voice: VoicePreparationModel.Phase = .notPrepared
        var startError: String?
        var keyPresent = true
        var talkKey: TalkKeyChoice = .default
        var spend: SpendPresentation?
        /// The menu's ✓ (on, or on its way).
        var continuousListening = false
        /// Really listening: the ear icon and «in ascolto».
        var continuousListeningActive = false
        /// «Ascolta solo me»: Kit's state (its ✓, and whether it shows).
        var ownerVoice = OwnerVoiceState()
        /// The whole last reply (in memory only): shown whole on demand.
        var lastReply: String?
        /// The live board is open.
        var boardOpen = false
    }

    var onCommand: ((String) -> Void)?
    var onModeRequest: ((ExecutionMode) -> Void)?
    var onStop: (() -> Void)?
    var onContinuousListening: (() -> Void)?
    var onOnlyOwner: (() -> Void)?
    var onBoard: (() -> Void)?
    var onOnboarding: (() -> Void)?
    var onSettings: (() -> Void)?
    var onJournal: (() -> Void)?
    var onLastReply: (() -> Void)?
    var onMenuWillOpen: (() -> Void)?
    /// Told when the menu opens and closes.
    let ownMenu = OwnMenu()

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let stateItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let problemItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let dryRunItem = NSMenuItem()
    private let actItem = NSMenuItem()
    private let spendSeparator = NSMenuItem.separator()
    private let spendTitleItem = NSMenuItem()
    private let spendItem = NSMenuItem()
    private let spendView = SpendMenuView()
    private let continuousItem = NSMenuItem()
    private let onlyOwnerItem = NSMenuItem()
    private let boardItem = NSMenuItem()
    private let stopItem = NSMenuItem()
    private let lastReplyItem = NSMenuItem()
    private let settingsItem = NSMenuItem()
    private let moreItem = NSMenuItem()
    private let permissionsItem = NSMenuItem()
    private let journalItem = NSMenuItem()
    private let quitItem = NSMenuItem()
    private let commandField: CommandFieldView
    private var snapshot = Snapshot()
    /// This menu session was opened by OnlySky's own input: nothing in it may act.
    private var openingRefused = false

    init(scheduler: Scheduling) {
        commandField = CommandFieldView(model: CommandFieldModel(scheduler: scheduler, ownPID: UserInput.ownPID))
        super.init()
        buildMenu()
        writeTitles()
        render()
    }

    func languageChanged() {
        writeTitles()
        render()
    }

    func update(_ newSnapshot: Snapshot) {
        guard newSnapshot != snapshot else { return }
        snapshot = newSnapshot
        render()
    }

    func update(state: SessionState) {
        var next = snapshot
        next.state = state
        update(next)
    }

    var current: Snapshot { snapshot }

    // MARK: - Menu

    private func buildMenu() {
        menu.delegate = self
        menu.autoenablesItems = false
        stateItem.isEnabled = false
        problemItem.isEnabled = false
        problemItem.image = Self.symbol("exclamationmark.triangle.fill")
        menu.addItem(stateItem)
        menu.addItem(problemItem)

        let fieldItem = NSMenuItem()
        fieldItem.view = commandField
        commandField.onSubmit = { [weak self] text in
            guard let self, !self.openingRefused else { return }
            self.menu.cancelTracking()
            self.onCommand?(text)
        }
        menu.addItem(fieldItem)
        continuousItem.target = self
        continuousItem.action = #selector(toggleContinuousListening)
        menu.addItem(continuousItem)
        continuousItem.image = Self.symbol("waveform")
        onlyOwnerItem.target = self
        onlyOwnerItem.action = #selector(toggleOnlyOwner)
        onlyOwnerItem.image = Self.symbol("person.wave.2")
        menu.addItem(onlyOwnerItem)
        boardItem.target = self
        boardItem.action = #selector(openBoard)
        boardItem.image = Self.symbol("point.3.connected.trianglepath.dotted")
        menu.addItem(boardItem)
        stopItem.image = Self.symbol("stop.circle")
        lastReplyItem.image = Self.symbol("text.bubble")
        stopItem.target = self
        stopItem.action = #selector(stop)
        menu.addItem(stopItem)
        lastReplyItem.target = self
        lastReplyItem.action = #selector(openLastReply)
        menu.addItem(lastReplyItem)

        menu.addItem(.separator())
        dryRunItem.target = self
        dryRunItem.action = #selector(chooseDryRun)
        actItem.target = self
        actItem.action = #selector(chooseAct)
        dryRunItem.image = Self.symbol("hand.point.up.left")
        actItem.image = Self.symbol("cursorarrow.click")
        menu.addItem(dryRunItem)
        menu.addItem(actItem)

        menu.addItem(spendSeparator)
        spendTitleItem.isEnabled = false
        spendItem.view = spendView
        menu.addItem(spendTitleItem)
        menu.addItem(spendItem)

        menu.addItem(.separator())
        add(settingsItem, to: menu, action: #selector(openSettings), key: ",", symbol: "gearshape")
        let more = NSMenu()
        more.autoenablesItems = false
        add(permissionsItem, to: more, action: #selector(openOnboarding), symbol: "checkmark.shield")
        add(journalItem, to: more, action: #selector(openJournal), symbol: "book.closed")
        moreItem.image = Self.symbol("ellipsis.circle")
        moreItem.submenu = more
        menu.addItem(moreItem)
        add(quitItem, to: menu, action: #selector(quit), key: "q", symbol: "power")
        self.item.menu = menu
    }

    private func add(_ item: NSMenuItem, to menu: NSMenu, action: Selector, key: String = "", symbol: String) {
        item.target = self
        item.action = action
        item.keyEquivalent = key
        item.image = Self.symbol(symbol)
        menu.addItem(item)
    }

    /// Every fixed text of the menu, in the interface's language (`render` writes those that follow the state). A menu keeps what it is
    /// given, so this runs again when the language changes.
    private func writeTitles() {
        spendTitleItem.title = SpendPresentation.sectionTitle
        continuousItem.title = StatusMenuLabels.continuousListening
        continuousItem.toolTip = StatusMenuLabels.continuousListeningHint
        onlyOwnerItem.title = OwnerVoiceTexts.onlyOwner
        onlyOwnerItem.toolTip = OwnerVoiceTexts.onlyOwnerCaption(available: true)
        boardItem.title = BoardTexts.menuTitle
        boardItem.toolTip = BoardTexts.menuHint
        stopItem.title = StatusMenuLabels.stop
        stopItem.subtitle = StatusMenuLabels.stopHint
        lastReplyItem.title = StatusMenuLabels.lastReply
        settingsItem.title = StatusMenuLabels.settings
        moreItem.title = StatusMenuLabels.more
        moreItem.submenu?.title = StatusMenuLabels.more
        permissionsItem.title = StatusMenuLabels.permissionsAndVoice
        journalItem.title = StatusMenuLabels.journal
        quitItem.title = StatusMenuLabels.quit
        commandField.languageChanged()
    }

    /// Decoration: the title says it all, so no description.
    private static func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    private func render() {
        let presentation = StatusPresentation(state: snapshot.state, continuousListening: snapshot.continuousListeningActive)
        let icon = StatusIcon.image(state: snapshot.state, continuousListening: snapshot.continuousListeningActive)
        icon.accessibilityDescription = "OnlySky: \(presentation.label)"
        item.button?.image = icon
        item.button?.title = ""
        stateItem.image = icon
        item.button?.toolTip = "OnlySky — \(presentation.label)"
        stateItem.title = StatusMenuLines.state(
            snapshot.state, mode: snapshot.mode.selected, continuousListening: snapshot.continuousListeningActive
        )
        let problem = StatusMenuLines.problem(
            startError: snapshot.startError, talkKeyActive: snapshot.listening, keyPresent: snapshot.keyPresent, voice: snapshot.voice
        )
        problemItem.title = problem ?? ""
        problemItem.isHidden = problem == nil
        continuousItem.state = snapshot.continuousListening ? .on : .off
        continuousItem.subtitle = StatusMenuLabels.continuousListeningShortcut(snapshot.talkKey)
        onlyOwnerItem.isHidden = !OwnerVoiceTexts.showsInMenu(snapshot.ownerVoice)
        onlyOwnerItem.state = snapshot.ownerVoice.onlyOwner ? .on : .off
        boardItem.state = snapshot.boardOpen ? .on : .off
        stopItem.isEnabled = StatusMenuLines.stopEnabled(state: snapshot.state, continuousListening: snapshot.continuousListening)
        lastReplyItem.isHidden = snapshot.lastReply == nil
        lastReplyItem.toolTip = snapshot.lastReply.map(StatusMenuLabels.lastReplyPreview)
        // ✓ on the running mode; a pending one is marked "mixed" (–) and says when it starts.
        dryRunItem.state = Self.itemState(.dryRun, snapshot.mode)
        actItem.state = Self.itemState(.act, snapshot.mode)
        dryRunItem.title = snapshot.mode.pendingTitle(for: .dryRun) ?? ModeTexts.menuTitle(.dryRun)
        actItem.title = snapshot.mode.pendingTitle(for: .act) ?? ModeTexts.menuTitle(.act)
        if let spend = snapshot.spend {
            spendView.show(spend)
        }
        for item in [spendSeparator, spendTitleItem, spendItem] {
            item.isHidden = snapshot.spend == nil
        }
    }

    private static func itemState(_ mode: ExecutionMode, _ display: ModeDisplay) -> NSControl.StateValue {
        if display.selected == mode { return .on }
        return display.pending == mode ? .mixed : .off
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        commandField.reset()
        guard UserInput.allows(StatusMenuAction.open.sensitivity, "menu open") else {
            openingRefused = true
            menu.cancelTracking()
            // Also on the tracking loop's next pass, in case the menu was not tracking yet.
            RunLoop.main.perform(inModes: [.eventTracking, .default]) { [weak self] in
                MainActor.assumeIsolated { self?.menu.cancelTracking() }
            }
            return
        }
        openingRefused = false
        ownMenu.opened()
        onMenuWillOpen?()
        // The menu's window exists only once it is open: focus the field on the next pass of the
        // event-tracking run loop, so the user can type at once.
        let field = commandField
        RunLoop.main.perform(inModes: [.eventTracking, .default]) {
            MainActor.assumeIsolated { field.focus() }
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        openingRefused = false
        ownMenu.closed()
        commandField.reset()
    }

    // MARK: - Actions

    /// The event behind this menu action may drive it (and the menu was not opened by OnlySky itself).
    private func allows(_ action: StatusMenuAction) -> Bool {
        allows(action.sensitivity, action.rawValue)
    }

    private func allows(_ sensitivity: InputSensitivity, _ name: String) -> Bool {
        guard !openingRefused else {
            UserInput.accept(.synthetic, "menu \(name) (menu opened by OnlySky)")
            return false
        }
        return UserInput.allows(sensitivity, "menu \(name)")
    }

    @objc private func stop() { if allows(.stop) { onStop?() } }
    @objc private func toggleContinuousListening() { if allows(.continuousListening) { onContinuousListening?() } }
    @objc private func toggleOnlyOwner() { if allows(.onlyOwner) { onOnlyOwner?() } }
    /// Guarded: it listens from then on.
    @objc private func openBoard() { if allows(.guarded, "board") { onBoard?() } }
    @objc private func chooseDryRun() { if allows(.chooseDryRun) { onModeRequest?(.dryRun) } }
    @objc private func chooseAct() { if allows(.chooseAct) { onModeRequest?(.act) } }
    @objc private func openOnboarding() { if allows(.onboarding) { onOnboarding?() } }
    @objc private func openSettings() { if allows(.settings) { onSettings?() } }
    @objc private func openJournal() { if allows(.journal) { onJournal?() } }
    @objc private func openLastReply() { if allows(.lastReply) { onLastReply?() } }
    @objc private func quit() { if allows(.quit) { NSApp.terminate(nil) } }
}
