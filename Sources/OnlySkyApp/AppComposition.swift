// OnlySkyApp — the composition root: builds the view models and windows and wires them to the session.
//
// Launch path (nothing here prompts, downloads, records or reads the key's value):
//  • preferences from the app's UserDefaults; "agisci" reset to dry-run unless "ricorda" (SettingsModel);
//  • API key status via `KeychainStore.contains` (attributes only); Kit's in-memory key forgotten after a
//    save or a removal;
//  • the session built by Kit's `LiveComposition`, which reads the key only if `contains` says it exists;
//  • the event tap started only if `AXIsProcessTrusted()` (SessionCoordinator; EventTapMonitor checks again);
//  • the voice model prepared only if a previous launch succeeded and it is still on disk;
//  • permissions read with Platform's check-only `Permissions.status()`; the onboarding window shown on
//    first launch or when one of the three is missing;
//  • one bar at the bottom centre (`BarModel`) for everything OnlySky shows, replies written there and
//    spoken only if the owner asks;
//  • continuous listening off, unless the owner chose to resume it (and accepted its explanation, and its
//    model is on disk); its model is downloaded only from the explanation sheet's button;
//  • «Ascolta solo me» given back to the session if it was on; the voice recogniser downloaded only from its button in
//    Impostazioni › Voce;
//  • no live board: it opens when it is asked for, by voice or with «Lavagna» in the menu.
import AppKit
import Combine
import OnlySkyAppCore
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import OnlySkyPlatform
import OnlySkySpeech
import UniformTypeIdentifiers

@MainActor
final class AppComposition {
    /// After a typed command the menu closes; give focus back to the user's app before reading it.
    static let typedCommandDelay: Duration = .milliseconds(250)

    let language: LanguageModel
    let preferences = AppPreferences.live()
    let scheduler = LiveScheduler()
    let permissions = LivePermissions()
    /// Parakeet and Apple's recogniser together; the voice model to download is still Parakeet's alone.
    let transcriber: BlendedTranscriber
    let speaker = SpeakerFactory.makeDefault()

    let settings: SettingsModel
    let apiKey: APIKeyModel
    let voice: VoicePreparationModel
    let onboarding: OnboardingModel
    let approval: ApprovalModel
    let ring: RingModel
    /// OnlySky's own drawn cursor: dry-run and Guida, and Azione while it shows or teaches.
    let cursor: CursorModel
    /// Azione: the click, where it was performed (the real pointer goes there by itself).
    let ripple: ClickRippleModel
    /// Guida: the cursor beside the point the owner has to click, with the note's bubble.
    let guidance: GuidanceModel
    /// Marks and a card over the apps (`draw_on_screen`).
    let drawings: DrawingsModel
    /// A number over each control («mostra i numeri»).
    let numbers: NumbersModel
    /// «Cosa posso dire?»: the sentences, a page at a time.
    let help: HelpModel
    let coordinator: SessionCoordinator
    let listeningModel = LiveListeningModel()
    let continuous: ContinuousListeningModel
    /// «Ascolta solo me», the voice recogniser's download, forgetting the voice.
    let ownerVoice: OwnerVoiceModel
    /// The learning window's.
    let enrolment: VoiceEnrolmentModel
    /// The bar at the bottom centre: transcript, sentence, action, reply, warnings.
    let bar: BarModel
    /// The live board: a diagram drawn while people talk.
    let board: BoardModel
    /// The owner's answer to a confirmation is not «you used mouse or keyboard» (shared by every session).
    let quiet = ConfirmationQuietWindow()

    private let approvalPanel: ApprovalPanelController
    private let ringWindow: RingWindowController
    private let cursorWindow: CursorWindowController
    private let rippleWindow: ClickRippleWindowController
    private let barWindow: BarWindowController
    private let guidanceWindow: GuidanceBubbleWindowController
    private let drawingsWindow: DrawingsWindowController
    private let numbersWindow: NumbersWindowController
    private let helpWindow: HelpWindowController
    private let boardWindow: BoardWindowController
    /// «Salva…» on the board, while it asks where.
    private var boardSavePanel: NSSavePanel?
    private let boardLinks: BoardLinks
    /// Kit's `OverlayClearing`: before every live hit-test, the overlays on the points go (models, then windows).
    private let clearance = OverlayClearance()
    private let statusItem: StatusItemController
    private let typingPanel: TypingPanelController
    private var settingsWindow: HostedWindowController?
    private let settingsTab = PassthroughSubject<SettingsTab, Never>()
    private var onboardingWindow: HostedWindowController?
    private var continuousWindow: HostedWindowController?
    private var learningWindow: HostedWindowController?
    private var lastReplyWindow: HostedWindowController?
    private let talkTap = TalkTapTarget()
    private var subscriptions: Set<AnyCancellable> = []

    init(language: LanguageModel) {
        self.language = language
        let transcriber = LiveComposition.makeTranscriber(languages: language.spoken)
        self.transcriber = transcriber
        settings = SettingsModel(store: preferences)
        // After a save or a removal Kit must read the Keychain again (it keeps the key in memory).
        apiKey = APIKeyModel(store: KeychainStore(), forgetCachedKey: { LiveComposition.forgetCachedKey() })
        voice = VoicePreparationModel(
            engine: TranscriberPreparation(transcriber: transcriber),
            store: preferences,
            isModelCached: { ParakeetTranscriber.isModelCached }
        )
        // Now, not once the windows below and the first session are made: it is the longest wait of a launch, and goes on beside them.
        voice.launch()
        onboarding = OnboardingModel(checker: permissions, requester: permissions, scheduler: scheduler)
        approval = ApprovalModel(scheduler: scheduler)
        approvalPanel = ApprovalPanelController(model: approval)
        ring = RingModel()
        ringWindow = RingWindowController(model: ring)
        cursor = CursorModel(scheduler: scheduler)
        cursorWindow = CursorWindowController(model: cursor)
        ripple = ClickRippleModel(scheduler: scheduler)
        rippleWindow = ClickRippleWindowController(model: ripple)
        guidance = GuidanceModel(cursor: cursor)
        guidanceWindow = GuidanceBubbleWindowController(model: guidance)
        drawings = DrawingsModel()
        drawings.follow(guidance)
        drawingsWindow = DrawingsWindowController(model: drawings)
        numbers = NumbersModel()
        numbersWindow = NumbersWindowController(model: numbers)
        help = HelpModel(scheduler: scheduler)
        help.onAnnounce = { BarWindowController.announce($0) }
        helpWindow = HelpWindowController(model: help)
        bar = BarModel(scheduler: scheduler)
        bar.follow(guidance)
        bar.onAnnounce = { BarWindowController.announce($0) }
        barWindow = BarWindowController(model: bar)
        // The session and the save panel are reached through this: both come after the model.
        let boardLinks = BoardLinks()
        self.boardLinks = boardLinks
        board = BoardModel(
            scheduler: scheduler, session: { boardLinks.session?() }, copy: Self.copyPicture, save: { boardLinks.save?($0, $1) }
        )
        boardWindow = BoardWindowController(
            model: board,
            stage: BoardStage(model: board, scheduler: scheduler, reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }),
            store: preferences
        )
        statusItem = StatusItemController(scheduler: scheduler)
        typingPanel = TypingPanelController(scheduler: scheduler, ownMenu: statusItem.ownMenu)
        // Models first (each window follows its model synchronously), then each window's own check.
        let members: [any HitTestClearing] = [
            cursor, ripple, bar, ring, guidance, drawings, numbers, help, board,
            cursorWindow, rippleWindow, barWindow, ringWindow, guidanceWindow, drawingsWindow, numbersWindow, helpWindow, boardWindow,
        ]
        for member in members { clearance.add(member) }
        let overlays = SessionOverlayClearing(clearance: clearance)

        let confirmer = LiveConfirmer(model: approval)
        let speaker = speaker
        let talkTap = talkTap
        let quiet = quiet
        // A short tap on the talk key toggles continuous listening (from the event tap's task).
        let onTalkTap: @Sendable () -> Void = { Task { @MainActor in talkTap.action?() } }
        let bar = bar
        let ownerPreferences = settings.ownerPreferences
        let ownMenu = statusItem.ownMenu
        let cutReply = bar.cutReply
        let helpOnScreen = help.onScreen
        let pace = settings.paceInUse
        let alertChoices = settings.alertChoices
        let workArea: @Sendable (WorkArea) -> Void = { area in Task { @MainActor in bar.setWorkArea(area) } }
        let coordinator = SessionCoordinator(
            settings: settings, voice: voice, permissions: permissions, scheduler: scheduler, approval: approval
        ) { configuration in
            LiveSessionHandle(
                configuration: configuration, confirmer: confirmer, transcriber: transcriber, speaker: speaker, quiet: quiet,
                overlays: overlays, workArea: workArea, ownerPreferences: ownerPreferences, ownMenu: ownMenu, cutReply: cutReply, helpOnScreen: helpOnScreen,
                pace: pace, alertChoices: alertChoices, onTalkTap: onTalkTap
            )
        }
        self.coordinator = coordinator
        continuous = ContinuousListeningModel(store: preferences, preparer: listeningModel, scheduler: scheduler) { [weak coordinator] in
            coordinator?.session
        }
        ownerVoice = OwnerVoiceModel(store: preferences, downloadDescription: LiveComposition.voiceModelDownloadDescription) { [weak coordinator] in
            coordinator?.session
        }
        enrolment = VoiceEnrolmentModel(language: { language.spoken.first ?? language.interface }) { [weak coordinator] in coordinator?.session }
        boardLinks.session = { [weak coordinator] in coordinator?.session }
    }

    func launch() {
        wire()
        coordinator.launch()
        continuous.launch()
        onboarding.refresh()
        let firstLaunch = !(preferences.object(forKey: PreferenceKey.onboardingShown) as? Bool ?? false)
        if let status = onboarding.status, OnboardingModel.shouldShowAtLaunch(firstLaunch: firstLaunch, status: status) {
            showOnboarding()
        }
        refreshStatusItem()
    }

    func shutdown() {
        onboarding.stopPolling()
        enrolment.end()
        coordinator.shutdown()
    }

    // MARK: - Wiring

    private func wire() {
        language.onInterfaceChange = { [weak self] in self?.languageChanged() }
        language.onSpokenChange = { [transcriber] in transcriber.listen(for: $0) }
        approval.onPresented = { [weak settings] in
            if settings?.approvalSound == true { AlertSound.play() }
        }
        approval.hearsOwner = { [weak continuous] in continuous?.status == .on }
        // The bar is never over the approval panel, and off the live board when there is another place.
        barWindow.approvalPanel = { [weak approvalPanel] in approvalPanel?.visibleFrame }
        barWindow.board = { [weak boardWindow] in boardWindow?.visibleFrame }
        barWindow.card = { [weak drawingsWindow] in drawingsWindow?.cardFrame }
        barWindow.help = { [weak helpWindow] in helpWindow?.visibleFrame }
        helpWindow.bar = { [weak barWindow] in barWindow?.visibleFrame }
        help.textSize = { [weak bar] in bar?.look.size ?? .standard }
        approvalPanel.onShown = { [weak barWindow, weak drawings, weak approvalPanel] in
            // Nothing drawn covers what the owner reads and clicks to approve.
            if let frame = approvalPanel?.visibleFrame, let height = MainScreen.height {
                drawings?.approvalShown(frame: ScreenGeometry.topLeftRect(fromAppKit: frame, mainScreenHeight: height))
            }
            barWindow?.approvalShown()
        }
        coordinator.onEvent = { [weak self] event in
            guard let self else { return }
            bar.apply(event)
            if case .instructionQueued(let text) = event { approval.ownerSaid(text) }
            switch event {
            case .willPerform, .guidancePoint: cursorWindow.syncEnvironment()
            default: break
            }
            cursor.apply(event)
            ripple.apply(event)
            guidance.apply(event)
            drawings.apply(event)
            numbers.apply(event)
            help.apply(event)
            board.apply(event)
            if case .state(let state) = event { statusItem.update(state: state) }
            if case .continuousListening(let status) = event { continuous.apply(ListeningSwitchStatus(status)) }
            if case .killSwitch = event { continuous.killSwitch() }
            // An automatic switch-on (launch, rebuild) waits for the session's voice.
            if case .voice(let voice) = event { continuous.voiceChanged(voice) }
            if case .voiceState(let state) = event { ownerVoice.apply(state) }
            if case .bar(let commands) = event { bar.apply(.voiceNotice(settings.applyToBar(commands, current: barWindow.slot))) }
            if case .pace(let command) = event { bar.apply(.voiceNotice(settings.applyToPace(command))) }
        }
        settings.$barLook.sink { [bar] look in bar.look = look }.store(in: &subscriptions)
        // «Ascolta solo me» goes to each new session before it listens, from what the one before last knew.
        coordinator.onSessionBuilt = { [weak self] session in self?.ownerVoice.sessionBuilt(session) }
        coordinator.onSessionEnding = { [weak self] session in self?.ownerVoice.sessionEnding(session) }
        enrolment.onLearned = { [weak self] in self?.ownerVoice.refresh() }
        ownerVoice.$state
            .sink { [weak self] state in
                guard let self else { return }
                var snapshot = statusItem.current
                snapshot.ownerVoice = state
                statusItem.update(snapshot)
            }
            .store(in: &subscriptions)
        coordinator.onStatusChange = { [weak self] in
            self?.refreshStatusItem()
        }
        // The old session's last words are on the bar, none of the new one's yet.
        coordinator.onSessionShown = { [weak self] configuration in self?.showSession(configuration) }
        apiKey.onChange = { [weak self] in self?.coordinator.rebuild() }
        coordinator.onNotice = { [weak self] text in self?.bar.showNotice(text) }
        // The confirmation's target: a dashed amber ring while the approval panel is up, gone with it.
        ring.follow(approval)
        // User activity is held back while the panel is up and just after it is answered.
        approval.$prompt
            .map { $0 != nil }
            .removeDuplicates()
            .dropFirst()
            .sink { [quiet] up in up ? quiet.confirmationShown() : quiet.confirmationAnswered() }
            .store(in: &subscriptions)
        // The frame a confirmation is about stays out of the bar's way until the action's outcome.
        approval.$prompt
            .compactMap { $0 }
            .sink { [weak self] prompt in
                self?.bar.confirmationShown(frame: prompt.targetFrame)
                self?.cursor.confirmationShown(frame: prompt.targetFrame)
                self?.board.confirmationShown(frame: prompt.targetFrame)
            }
            .store(in: &subscriptions)
        // «Lavagna» ✓ while the board is open, out of the way or not.
        board.$display
            .map { $0 != nil }
            .removeDuplicates()
            .sink { [weak self] isOpen in
                guard let self else { return }
                var snapshot = statusItem.current
                snapshot.boardOpen = isOpen
                statusItem.update(snapshot)
            }
            .store(in: &subscriptions)
        boardLinks.save = { [weak self] png, name in self?.saveBoard(png, name: name) }
        // The last reply, previewed in the menu.
        bar.$lastReply
            .sink { [weak self] reply in
                guard let self else { return }
                var snapshot = statusItem.current
                snapshot.lastReply = reply
                statusItem.update(snapshot)
            }
            .store(in: &subscriptions)
        onboarding.onStatusChange = { [weak self] _ in
            self?.coordinator.permissionsMayHaveChanged()
            self?.refreshStatusItem()
        }
        voice.$phase
            .sink { [weak self] phase in
                guard let self else { return }
                // «Voce in preparazione» only while the model is really being prepared.
                bar.voicePhase = phase
                var snapshot = statusItem.current
                snapshot.voice = phase
                statusItem.update(snapshot)
            }
            .store(in: &subscriptions)
        // The running session's mode, with a requested one as pending (not just `settings.mode`).
        coordinator.modeStatus.$display
            .sink { [weak self] display in
                guard let self else { return }
                var snapshot = statusItem.current
                snapshot.mode = display
                statusItem.update(snapshot)
            }
            .store(in: &subscriptions)
        // The menu's problem line (API key missing) and the talk key named under «Ascolto continuo».
        apiKey.$status
            .sink { [weak self] status in
                guard let self else { return }
                var snapshot = statusItem.current
                snapshot.keyPresent = status == .present
                statusItem.update(snapshot)
            }
            .store(in: &subscriptions)
        settings.$talkKey
            .sink { [weak self] key in
                guard let self else { return }
                var snapshot = statusItem.current
                snapshot.talkKey = key
                statusItem.update(snapshot)
            }
            .store(in: &subscriptions)
        settings.$typeShortcut
            .sink { [weak self] shortcut in
                // Another app may have these keys: then the menu does not promise them.
                let works = self?.typingPanel.listen(for: shortcut) == true
                self?.statusItem.setTypeShortcut(works ? shortcut : .off)
            }
            .store(in: &subscriptions)
        // This month's API spend (read after every turn and when the menu opens).
        coordinator.spendStatus.$spend
            .sink { [weak self] spend in
                guard let self else { return }
                var snapshot = statusItem.current
                snapshot.spend = spend.map(SpendPresentation.init)
                statusItem.update(snapshot)
            }
            .store(in: &subscriptions)
        // Continuous listening: ✓ in the menu (on or starting), the ear icon and the bar's «In ascolto» pill.
        continuous.$status
            .sink { [weak self] status in
                guard let self else { return }
                bar.continuousListening = status == .on
                var snapshot = statusItem.current
                snapshot.continuousListening = status == .on || status == .starting
                snapshot.continuousListeningActive = status == .on
                statusItem.update(snapshot)
            }
            .store(in: &subscriptions)
        // The explanation sheet's window follows the model (after the model stored its value).
        continuous.$sheet
            .map { $0 != nil }
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] visible in self?.showContinuousSheet(visible) }
            .store(in: &subscriptions)
        talkTap.action = { [weak self] in self?.continuous.toggle() }
        // An approval held a hide back (its panel needed the keyboard): try again once it is answered.
        approval.onFinished = { [weak self] in
            DispatchQueue.main.async { self?.hideIfNoWindowIsOpen() }
        }

        let submit: (String) -> Void = { [weak self] text in
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: Self.typedCommandDelay)
                self?.statusItem.ownMenu.handedOver()
                self?.coordinator.submit(typed: text)
            }
        }
        statusItem.onCommand = submit
        typingPanel.onCommand = submit
        typingPanel.onKeyboardFree = { [weak self] in self?.approvalPanel.takeKeyboard() }
        statusItem.onModeRequest = { [weak self] mode in self?.requestMode(mode) }
        statusItem.onStop = { [weak self] in
            self?.bar.ownerStopped()
            self?.coordinator.cancelTurn()
        }
        statusItem.onContinuousListening = { [weak self] in self?.continuous.toggle() }
        statusItem.onOnlyOwner = { [weak self] in
            guard let self else { return }
            ownerVoice.setOnlyOwner(!ownerVoice.state.onlyOwner)
        }
        statusItem.onBoard = { [weak self] in self?.board.open() }
        statusItem.onHelp = { [weak self] in
            guard let self else { return }
            // With no session (a permission missing) there is nothing to ask what is in front.
            if let session = coordinator.session { session.showHelp() } else { help.open(HelpScene()) }
        }
        statusItem.onRemoveAlert = { [weak self] id in
            self?.coordinator.session?.removeAlert(id)
            self?.refreshStatusItem()
        }
        statusItem.onStopTask = { [weak self] id in
            self?.coordinator.session?.stopBackgroundTask(id)
            self?.refreshStatusItem()
        }
        statusItem.onRemoveAllAlerts = { [weak self] in
            self?.coordinator.session?.removeAllAlerts()
            self?.refreshStatusItem()
        }
        statusItem.onOnboarding = { [weak self] in self?.showOnboarding() }
        statusItem.onSettings = { [weak self] in self?.showSettings() }
        statusItem.onAPIKey = { [weak self] in self?.showSettings(.apiKey) }
        statusItem.onJournal = { Self.openJournal() }
        statusItem.onLastReply = { [weak self] in self?.showLastReply() }
        statusItem.onTick = { [weak self] in self?.refreshStatusItem() }
        // A confirmation that was waiting under it has the keyboard again.
        statusItem.onKeyboardFree = { [weak self] in self?.approvalPanel.takeKeyboard() }
        statusItem.onWillOpen = { [weak self] in
            self?.coordinator.permissionsMayHaveChanged()
            self?.apiKey.refresh()
            self?.coordinator.refreshMonthlySpend()
            self?.ownerVoice.refresh()
            self?.refreshStatusItem()
        }
    }

    /// Whatever keeps a text instead of asking for it at each drawing: AppKit's menus and titles, and the views it hosts.
    private func languageChanged() {
        MainMenu.languageChanged()
        statusItem.languageChanged()
        typingPanel.languageChanged()
        refreshStatusItem()
        for window in [settingsWindow, onboardingWindow, continuousWindow, learningWindow, lastReplyWindow] { window?.languageChanged() }
        continuous.languageChanged()
        bar.languageChanged()
        help.languageChanged()
        boardWindow.languageChanged()
        approval.languageChanged()
    }

    private func refreshStatusItem() {
        var snapshot = statusItem.current
        snapshot.mode = coordinator.modeStatus.display
        snapshot.listening = coordinator.isListening
        snapshot.voice = voice.phase
        snapshot.startError = coordinator.startError
        snapshot.keyPresent = apiKey.status == .present
        snapshot.talkKey = settings.talkKey
        snapshot.spend = coordinator.spendStatus.presentation
        snapshot.continuousListening = continuous.isChecked
        snapshot.continuousListeningActive = continuous.status == .on
        snapshot.ownerVoice = ownerVoice.state
        snapshot.lastReply = bar.lastReply
        snapshot.boardOpen = board.display != nil
        snapshot.tasks = coordinator.session?.backgroundTasks ?? []
        snapshot.alerts = coordinator.session?.alerts ?? []
        statusItem.update(snapshot)
    }

    /// The overlays go over to a session that starts idle; nothing of the old one arrives any more. What it
    /// last wrote («Impostazioni cambiate: mi fermo.») stays on the bar for its reading time.
    private func showSession(_ configuration: SessionConfiguration) {
        bar.sessionReplaced()
        guidance.reset()
        drawings.reset()
        numbers.reset()
        help.close()
        cursor.reset()
        ripple.reset()
        bar.mode = configuration.mode
        cursor.mode = configuration.mode
        ripple.mode = configuration.mode
        // The old session's turn is over: a board that was out of its way comes back. What is on it, the new session says.
        board.apply(.state(.idle))
        if let prompt = approval.prompt {
            // The new session is already asking (its events were held back): that target stays marked.
            bar.confirmationShown(frame: prompt.targetFrame)
            cursor.confirmationShown(frame: prompt.targetFrame)
            board.confirmationShown(frame: prompt.targetFrame)
        } else {
            ring.reset()
        }
        statusItem.update(state: .idle)
        // The new session starts with continuous listening off: give it the owner's choice again.
        continuous.sessionBuiltIfNew(buildCount: coordinator.buildCount)
    }

    // MARK: - Actions

    /// Mode changes from the menu or the settings: the first switch to "agisci" shows the explanation.
    private func requestMode(_ mode: ExecutionMode) {
        guard settings.requestMode(mode) == .needsExplanation else { return }
        if ActModeExplanation.confirm() {
            settings.confirmActAfterExplanation()
        }
        hideIfNoWindowIsOpen()
    }

    /// `tab`: the one to open it on; nil, as it was left.
    private func showSettings(_ tab: SettingsTab? = nil) {
        if settingsWindow == nil {
            let view = SettingsView(
                language: language, settings: settings, apiKey: apiKey, modeStatus: coordinator.modeStatus, continuousListening: continuous,
                voice: ownerVoice, initialTab: tab ?? .general, openTab: settingsTab,
                learnVoice: { [weak self] in self?.showLearning() },
                forgetVoice: { [weak self] in
                    // Outside the button's own view update: the question is modal.
                    DispatchQueue.main.async {
                        if ForgetVoiceQuestion.confirm() { self?.ownerVoice.forget() }
                    }
                },
                eraseLog: {
                    DispatchQueue.main.async {
                        if EraseLogQuestion.confirm(), !LiveComposition.eraseJournal() { EraseLogQuestion.sayItFailed() }
                    }
                }
            ) { [weak self] mode in
                self?.requestMode(mode)
            }
            let window = HostedWindowController(title: SettingsTexts.windowTitle, language: language, content: view)
            window.onClose = { [weak self, weak window] in
                self?.apiKey.draft = ""
                self?.hideIfNoWindowIsOpen(closing: window)
            }
            settingsWindow = window
        } else if let tab {
            settingsTab.send(tab)
        }
        apiKey.refresh()
        ownerVoice.refresh()
        settingsWindow?.show()
    }

    /// The learning window. Closed in any way (Esc, its button, the title bar), the learning ends in Kit too.
    private func showLearning() {
        if learningWindow == nil {
            let view = VoiceLearningView(model: enrolment, voice: ownerVoice) { [weak self] in self?.learningWindow?.close() }
            let window = HostedWindowController(title: OwnerVoiceTexts.windowTitle, language: language, content: view)
            window.onClose = { [weak self, weak window] in
                self?.enrolment.end()
                self?.hideIfNoWindowIsOpen(closing: window)
            }
            learningWindow = window
        }
        enrolment.begin()
        learningWindow?.show()
    }

    private func showOnboarding() {
        preferences.set(true, forKey: PreferenceKey.onboardingShown)
        if onboardingWindow == nil {
            let view = OnboardingView(onboarding: onboarding, voice: voice, apiKey: apiKey) { [weak self] in
                self?.onboardingWindow?.close()
            }
            let window = HostedWindowController(title: OnboardingTexts.windowTitle, language: language, content: view)
            window.onClose = { [weak self, weak window] in
                self?.onboarding.stopPolling()
                self?.apiKey.draft = ""
                self?.hideIfNoWindowIsOpen(closing: window)
            }
            onboardingWindow = window
        }
        onboarding.startPolling()
        onboardingWindow?.show()
    }

    /// The continuous-listening explanation, shown while `continuous.sheet` is set; closing it cancels.
    private func showContinuousSheet(_ visible: Bool) {
        guard visible else {
            continuousWindow?.close()
            return
        }
        if continuousWindow == nil {
            let view = ContinuousListeningSheetView(model: continuous, settings: settings)
            let window = HostedWindowController(title: ContinuousListeningModel.windowTitle, language: language, content: view)
            window.onClose = { [weak self, weak window] in
                guard let self else { return }
                if continuous.sheet != nil { continuous.cancelSheet() }
                hideIfNoWindowIsOpen(closing: window)
            }
            continuousWindow = window
        }
        continuousWindow?.show()
    }

    /// The whole last reply (the bar shows at most 6 lines), selectable; in memory only.
    private func showLastReply() {
        guard let reply = bar.lastReply else { return }
        lastReplyWindow?.close()
        let window = HostedWindowController(title: StatusMenuLabels.lastReplyWindowTitle, language: language, content: LastReplyView(text: reply))
        window.onClose = { [weak self, weak window] in self?.hideIfNoWindowIsOpen(closing: window) }
        lastReplyWindow = window
        window.show()
    }

    private static func copyPicture(_ png: Data) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.setData(png, forType: .png)
    }

    /// «Salva…» on the board. Not modal: a confirmation that comes up meanwhile can still be answered, and is in front.
    private func saveBoard(_ png: Data, name: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = true
        panel.level = .modalPanel
        // Asked again: only the last picture. The new panel is there before the old one ends, so OnlySky does not hide between them.
        let earlier = boardSavePanel
        boardSavePanel = panel
        earlier?.cancel(nil)
        if NSApp.isHidden { NSApp.unhide(nil) }
        NSApp.activate()
        panel.begin { [weak self, weak panel] response in
            guard let self else { return }
            if response == .OK, let url = panel?.url {
                board.saved((try? png.write(to: url, options: .atomic)) != nil)
            }
            if boardSavePanel === panel { boardSavePanel = nil }
            hideIfNoWindowIsOpen()
        }
    }

    /// When OnlySky's last ordinary window closes (or the explanation alert ends with none open), hide the
    /// app: macOS then activates the app the user was in, so focus goes back there instead of staying on
    /// an invisible OnlySky. Not while an approval is pending (retried when it ends); the bar, ring and
    /// approval panel cannot be hidden, so they stay up (`AppHiding`).
    private func hideIfNoWindowIsOpen(closing: HostedWindowController? = nil) {
        let open = [settingsWindow, onboardingWindow, continuousWindow, learningWindow, lastReplyWindow].compactMap { $0 }.filter { $0 !== closing && $0.isVisible }
        let hide = AppHiding.shouldHide(otherWindowOpen: !open.isEmpty || boardSavePanel != nil, appActive: NSApp.isActive, approvalPending: approval.isPending)
        if hide { NSApp.hide(nil) }
    }

    private static func openJournal() {
        let directory = LiveComposition.journalDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(directory)
    }
}

/// What the board's model asks that exists only after it.
@MainActor
private final class BoardLinks {
    var session: (() -> (any BoardDriving)?)?
    var save: ((Data, String) -> Void)?
}
