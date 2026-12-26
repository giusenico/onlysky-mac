// OnlySkyKit — the live wiring of a session, shared by the CLI and the menu-bar app.
//
// The API key is read from the secret store lazily, at the first request that needs it and at most once per
// process (`LiveComposition+KeyCache`): building a composition reads no secret, so it shows no Keychain
// dialog. It is held only by the Claude clients' key providers, and never printed, logged, put in an error
// or a message, or written anywhere.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech

/// A secret store that can tell whether a secret exists without reading it (and so without any prompt).
public protocol SecretPresenceChecking {
    func contains(_ name: String) -> Bool
}

extension KeychainStore: SecretPresenceChecking {}

public enum APIKeyStatus: Equatable, Sendable {
    case present
    case absent
    /// The store failed; carries a message without the secret (e.g. an OSStatus).
    case unreadable(String)
}

public enum LiveComposition {
    /// Keychain account of the Anthropic API key (service `local.onlysky`).
    public static let apiKeyName = "anthropic-api-key"

    /// `~/Library/Application Support/OnlySky/journal/`.
    public static var journalDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("OnlySky/journal", isDirectory: true)
    }

    /// The owner forgets what they asked on past days: the activity log goes to the Trash. Whether all of it went.
    public static func eraseJournal() -> Bool { EarlierRequests.forget(directory: journalDirectory) }

    /// What depends on the API key. "Without a key" means the store holds none: that is checked by presence
    /// only, and the key itself is read at the first request.
    public struct ModelServices: Sendable {
        /// nil without a key.
        public let client: ClaudeClient?
        /// `HaikuExecutor`; nil without a key.
        public let executor: (any ActionLineStreaming)?
        /// With a key, layer 3 asks `ClaudeRiskScorer`; without, the deterministic layers decide alone.
        public let gate: SafetyGate
        /// From presence alone (`.present` or `.absent`): building reads no secret, so `.unreadable` shows up
        /// only at a request, as the model routes' message.
        public let keyStatus: APIKeyStatus
        /// The vision planner (level 5), on its own client reporting into the same cost meter; nil without a key.
        public let planner: ComputerUsePlanner?
        /// Continuous listening's addressee judge, on the risk scorer's client (same meter: its spend
        /// counts like the scorer's). Always there: without a key it answers unknown without a request.
        public var addresseeJudge: (any AddresseeJudging)? = nil
        /// Written replies to talk, on the judge's client (same meter); nil without a key: the planner route then says
        /// what is missing.
        public var conversationResponder: (any ConversationResponding)? = nil
        /// The live board's pen, on the same client (same meter); nil without a key.
        public var boardDrafter: (any BoardDrafting)? = nil
        /// What rewrites the text the owner has selected, on the same client (same meter); nil without a key.
        public var textEditor: (any TextEditing)? = nil
        /// Looks at the screen for the alerts nothing cheaper can tell; nil without a key.
        var screenJudge: (any ScreenJudging)? = nil
        /// What each request of these clients was, in numbers (`JournalDetails.requests`).
        public var requestLog = RequestLog()
        /// What a model route says when a request found no key (missing, blank, or unreadable).
        var keyUnavailableMessage: @Sendable () -> String = { Messages.missingKey }
    }

    /// The session's dependencies plus whether a key was found.
    public struct Composition: Sendable {
        public var dependencies: SessionDependencies
        public let keyStatus: APIKeyStatus
    }

    /// Reads no secret: the status comes from a presence check (attributes only, no Keychain prompt), and
    /// the key is read at the first request that needs it, at most once per process (until
    /// `forgetCachedKey()` or a rejection). An absent key is never read. A blank key counts as absent, which
    /// that first request finds out.
    public static func modelServices(
        secrets: any SecretStoring,
        http: any HTTPStreaming = URLSessionStreaming(),
        costMeter: CostMeter,
        policy: SafetyPolicy = .default,
        retryDelays: [TimeInterval] = [],
        outageDelays: [TimeInterval] = []
    ) -> ModelServices {
        let log = RequestLog()
        let apiKey = LazyAPIKey(name: apiKeyName, store: secrets)
        // The key is looked up on every request: read from the store at the first one, then from memory. A 401
        // makes the memory forget it, so a key replaced meanwhile (`onlysky key set`, the app's settings) is
        // read on the next request.
        let watched = KeyRejectionWatcher(http) { apiKey.forget() }
        let keyProvider: @Sendable () -> String? = { apiKey.current() }
        let client = ClaudeClient(keyProvider: keyProvider, http: watched, usage: costMeter, log: log, retryDelays: retryDelays)
        // Built with or without a key: without one it answers unknown and sends nothing.
        let judge = HaikuAddresseeJudge(client: client)
        let status = apiKey.presence
        guard status == .present else {
            return ModelServices(
                client: nil, executor: nil, gate: SafetyGate(policy: policy), keyStatus: status, planner: nil,
                addresseeJudge: judge, requestLog: log, keyUnavailableMessage: { apiKey.unavailableMessage }
            )
        }
        // The planner's conversation (screenshots, its own retries) on a client of its own; same transport
        // and same meter, so its spend counts against the turn's limit.
        let plannerClient = ClaudeClient(keyProvider: keyProvider, http: watched, usage: costMeter, log: log, retryDelays: retryDelays)
        return ModelServices(
            client: client,
            executor: HaikuExecutor(client: client),
            gate: SafetyGate(policy: policy, scorer: ClaudeRiskScorer(client: client)),
            keyStatus: .present,
            planner: ComputerUsePlanner(client: plannerClient, outageDelays: outageDelays),
            addresseeJudge: judge,
            conversationResponder: ConversationResponder(client: client),
            boardDrafter: BoardDrafter(client: client),
            textEditor: TextEditor(client: client),
            screenJudge: HaikuScreenJudge(client: client),
            requestLog: log,
            keyUnavailableMessage: { apiKey.unavailableMessage }
        )
    }

    /// The model side of a session's dependencies, as `makeDependencies` wires it: the executor, the gate
    /// with its scorer, the addressee judge, the prewarm, and what model routes say without a key. The
    /// planner goes into the escalation.
    static func applyModelServices(_ models: ModelServices, to dependencies: inout SessionDependencies) {
        dependencies.executor = models.executor
        dependencies.gate = models.gate
        let keyStatus = models.keyStatus
        dependencies.modelUnavailable = { modelUnavailableMessage(for: keyStatus) }
        dependencies.keyUnavailableMessage = models.keyUnavailableMessage
        // A bare HEAD with no key (`ClaudeClient.prewarm()`): it reads no secret either.
        if let client = models.client { dependencies.prewarm = { await client.prewarm() } }
        dependencies.addresseeJudge = models.addresseeJudge
        dependencies.conversationResponder = models.conversationResponder
        dependencies.boardDrafter = models.boardDrafter
        dependencies.textEditor = models.textEditor
        dependencies.screenJudge = models.screenJudge
        dependencies.requestLog = models.requestLog
    }

    /// Parakeet and Apple's recognisers together (`BlendedTranscriber`), one of Apple's and one list of app names for each
    /// language. Building it loads no model, whatever the languages: `prepare()` and `listen(for:)` load those in force.
    public static func makeTranscriber(
        parakeet: ParakeetTranscriber = ParakeetTranscriber(),
        names: [AppLanguage: KnownAppNames] = KnownAppNames.byLanguage(),
        languages: [AppLanguage] = LanguageSettings.loadAppSettings().spoken()
    ) -> BlendedTranscriber {
        let apple = AppLanguage.allCases.map { language in
            (language, AppleTranscriber(locale: language.locale, contextualStrings: { names[language]?.current() ?? [] }))
        }
        let transcriber = BlendedTranscriber(
            parakeet: parakeet, apple: Dictionary(uniqueKeysWithValues: apple), knownNames: { names[$0]?.current() ?? [] }
        )
        transcriber.listen(for: languages)
        return transcriber
    }

    /// The real system: Accessibility reader and actor, screen capture and settling, the two recognisers, the default
    /// speaker, microphone, event tap, Keychain, JSONL journal; Claude (executor, decider, planner) only if
    /// the Keychain holds a key; background tasks through the user's own Claude Code; the monthly spend
    /// ledger in Application Support (`monthlyCapUSD` defaults to `MonthlySpend.defaultCapUSD`).
    /// Building it prompts for nothing, reads no secret (the Keychain is asked for presence only; the key is
    /// read at the first model request), launches nothing and loads no model: `Session.start()` prepares
    /// the voice.
    public static func makeDependencies(
        confirmer: any ConfirmationAsking,
        secrets: any SecretStoring = KeychainStore(),
        policy: SafetyPolicy = .default,
        journalDirectory: URL = LiveComposition.journalDirectory,
        pointerMotion: @escaping @Sendable () -> PointerMotion = { .glide }
    ) -> Composition {
        let costMeter = CostMeter()
        let models = modelServices(
            secrets: secrets, costMeter: costMeter, policy: policy, retryDelays: ClaudeClient.usualRetryDelays,
            outageDelays: ComputerUsePlanner.usualOutageDelays
        )
        // One capturer for the planner's screenshots and the settler: exclusions are shared only within
        // one instance.
        let capturer = makeCapturer(policy: policy)
        // One microphone for push-to-talk and continuous listening: the session hands it over.
        let microphone = MicrophoneCapture()
        var dependencies = SessionDependencies(
            ui: makeReader(policy: policy),
            actor: makeActor(policy: policy, pointerMotion: pointerMotion),
            settler: capturer.makeSettler(),
            capturer: capturer,
            transcriber: makeTranscriber(),
            speaker: SpeakerFactory.makeDefault(),
            audio: microphone,
            input: EventTapMonitor(),
            confirmer: confirmer,
            executor: nil,
            gate: SafetyGate(policy: policy),
            // `JSONLJournal`'s lines plus each outcome's reason (`outcomeReasons`).
            journal: ReasonedJSONLJournal(directory: journalDirectory),
            costMeter: costMeter,
            escalation: PlannerEscalation(
                planner: models.planner, runner: makeBackgroundRunner()
            )
        )
        applyModelServices(models, to: &dependencies)
        applySystemLookups(to: &dependencies)
        dependencies.appWindows = AppWindows.reader(excludedBundleIDs: actorExclusions(policy: policy))
        // Built only: it takes the microphone when the owner switches it on, and never downloads its model
        // (`prepareContinuousListening()` does, on the owner's request).
        dependencies.continuousListener = VADContinuousListener(capture: microphone)
        // The monthly API spend cap: `~/Library/Application Support/OnlySky/usage/`, created
        // only when a turn has spent something.
        dependencies.monthlyLedger = MonthlyLedger.live
        dependencies.earlierRequests = { EarlierRequests.load(directory: journalDirectory, $0) }
        return Composition(dependencies: dependencies, keyStatus: models.keyStatus)
    }

    /// Claude Code's own spending estimate for one background task (`--max-budget-usd`). Generous: the flag
    /// may also stop plan-login tasks, and a lower one would cut ordinary long tasks short. A task that
    /// bills an API key is cancelled at its first report anyway (`Session.launchBackground`).
    public static let backgroundBudgetUSD = 10.0

    /// The background runner, with `backgroundBudgetUSD`.
    static func makeBackgroundRunner(
        locator: @escaping @Sendable () -> URL? = { ClaudeBinaryLocator.locate() },
        tasksRoot: URL = ClaudeCodeRunner.defaultTasksRoot,
        launcher: any ProcessLaunching = SystemProcessLauncher(),
        environment: [String: String] = ClaudeCodeRunner.inheritedEnvironment()
    ) -> ClaudeCodeRunner {
        ClaudeCodeRunner(
            locator: locator, tasksRoot: tasksRoot, launcher: launcher, environment: environment, maxBudgetUSD: backgroundBudgetUSD
        )
    }

    /// The reader of element tables, one per session. The policy's excluded apps and OnlySky itself are never asked to
    /// describe their elements (Electron apps show few until asked).
    public static func makeReader(policy: SafetyPolicy) -> AXUIReader {
        AXUIReader(excludedBundleIDs: actorExclusions(policy: policy))
    }

    /// One for the process: a session built anew after a change of settings still knows the app of before.
    private static let frontApps = FrontAppHistory()

    /// What the session asks the system without Accessibility: the window in front (no permission, no prompt) and the
    /// owner's web browser. Nothing is asked here.
    static func applySystemLookups(to dependencies: inout SessionDependencies) {
        dependencies.frontWindow = SystemFrontWindow()
        dependencies.defaultBrowser = { DefaultBrowser.appName() }
        dependencies.appNames = { AppNames.names(of: $0) }
        dependencies.installedApp = { AppNames.app(called: $0).map { OpenApp(name: $0.name, bundleID: $0.bundleID) } }
        dependencies.openApps = OpenApp.running
        dependencies.macFacts = .live
        let history = Self.frontApps
        dependencies.previousApp = { history.previous(to: $0).map { OpenApp(name: $0.name, bundleID: $0.bundleID) } }
        dependencies.downloads = { DownloadsFolder.names() }
        dependencies.downloadsAreUndecided = { DownloadsFolder.isUndecided }
        dependencies.askForDownloads = { await DownloadsFolder.ask() }
        dependencies.soundIsOff = { SoundOutput.isSilent }
        dependencies.seemsInCall = { SoundOutput.seemsInCall }
        dependencies.watchesScreen = true
        dependencies.screenIsOn = { CGDisplayIsAsleep(CGMainDisplayID()) == 0 }
        dependencies.screenIsLocked = { ScreenLock.isLocked }
        dependencies.ownerIsHere = { DisplayPower.ownerIsHere() }
        dependencies.secondsSinceInput = { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0) ?? .null) }
        dependencies.keepDisplayOn = { DisplayPower.keepOn() }
        dependencies.microphoneMayBeBack = { MicrophoneSignals.mayBeBack() }
        dependencies.screenMayHaveChanged = { ScreenSignals.mayHaveChanged() }
        dependencies.lidIsClosed = { DisplayPower.lidIsClosed }
        dependencies.pointerLocation = { CGEvent(source: nil)?.location }
        dependencies.folders = .live
    }

    /// The actor, built with the policy's excluded apps (fixed at construction: a settings change rebuilds
    /// the session, and with it the actor): `liveElement(at:)` never reads them and an expected point click
    /// never lands in them. OnlySky's own windows are always excluded by the platform too.
    /// `pointerMotion` is asked at each target: the owner's speed counts from the next action.
    static func makeActor(policy: SafetyPolicy, pointerMotion: @escaping @Sendable () -> PointerMotion = { .glide }) -> SystemActor {
        SystemActor(excludedBundleIDs: actorExclusions(policy: policy), pointerMotion: pointerMotion())
    }

    static func actorExclusions(policy: SafetyPolicy) -> Set<String> {
        policy.offLimitsBundleIDs
    }

    /// The screen capturer: the windows of the policy's excluded apps and of OnlySky itself are left out
    /// of every frame, wherever they are on screen (not only when frontmost). Building it captures nothing
    /// and asks for no permission.
    static func makeCapturer(policy: SafetyPolicy) -> ScreenCapturer {
        ScreenCapturer(excludedBundleIDs: policy.offLimitsBundleIDs)
    }

    // MARK: - Continuous listening

    /// True if the listening model (Silero VAD, ~2 MB) is on disk. Checks files only: loads nothing.
    public static var isContinuousListeningModelOnDisk: Bool {
        SileroVAD.isModelCached
    }

    /// For the download prompt: what `prepareContinuousListening()` fetches the first time, its size and
    /// its source.
    public static var continuousListeningDownloadDescription: String {
        VADContinuousListener.modelDownloadDescription
    }

    /// The explicit download: loads the listening model from disk, or first downloads it when it is not
    /// there. Call it only from the owner's explicit request; nothing else (not `Session.start()`, not
    /// `setContinuousListening`) ever downloads it. The model is shared by the whole process, so the
    /// session's listener can start afterwards.
    public static func prepareContinuousListening() async throws {
        try await SileroVAD().prepare()
    }

    // MARK: - Who is speaking

    /// The owner's voice as numbers, readable by this user only: `~/Library/Application Support/OnlySky/voice.json`.
    public static var voiceFile: URL {
        journalDirectory.deletingLastPathComponent().appendingPathComponent("voice.json")
    }

    /// Tells the owner's voice from the others. One for the process: its model stays loaded when the session is rebuilt. Making
    /// it reads and loads nothing. `makeDependencies` leaves it out, for the command line has no microphone: the app sets
    /// `dependencies.speakerIdentifier` to it.
    public static let speakerIdentifier: any SpeakerIdentifying = VoiceIdentifier(store: VoiceprintStore(url: voiceFile))

    /// For the download prompt: what `Session.downloadVoiceModel` fetches the first time, its size and its source.
    public static var voiceModelDownloadDescription: String {
        SpeakerRecognizer.modelDownloadDescription
    }

    /// What model routes say when there is no model.
    static func modelUnavailableMessage(for status: APIKeyStatus) -> String {
        if case .unreadable = status { return Messages.keyUnreadable }
        return Messages.missingKey
    }
}
