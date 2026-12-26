// OnlySkyApp — live adapters between the view models (OnlySkyAppCore) and the real system.
import AppKit
import OnlySkyAppCore
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import OnlySkyPlatform
import OnlySkySpeech

/// Platform's permission calls. `status()` is check-only; `request` / `openSettings` run only from a click
/// on an onboarding button (never at launch).
@MainActor
final class LivePermissions: PermissionChecking, PermissionRequesting {
    func status() -> PermissionStatus {
        Permissions.status()
    }

    func request(_ kind: PermissionKind) {
        switch kind {
        case .accessibility:
            Permissions.requestAccessibility()
        case .screenRecording:
            Permissions.requestScreenRecording()
        case .microphone:
            Task { _ = await Permissions.requestMicrophone() }
        case .inputMonitoring:
            Permissions.requestInputMonitoring()
        }
    }

    func openSettings(_ kind: PermissionKind) {
        NSWorkspace.shared.open(kind.settingsURL)
    }
}

/// The transcriber's preparation, for `VoicePreparationModel`. The instance is shared by every session the
/// app builds, so the model is loaded once.
final class TranscriberPreparation: VoicePreparing {
    let transcriber: BlendedTranscriber

    init(transcriber: BlendedTranscriber) {
        self.transcriber = transcriber
    }

    var isPrepared: Bool { transcriber.isPrepared }

    func prepare() async throws {
        try await transcriber.prepare()
    }
}

/// `ConfirmationAsking` for the session: the approval panel's model, on the main actor.
final class LiveConfirmer: ConfirmationAsking, @unchecked Sendable {
    private let model: ApprovalModel

    init(model: ApprovalModel) {
        self.model = model
    }

    func confirm(_ request: ConfirmationRequest) async -> ConfirmationReply {
        await model.request(request)
    }
}

/// A live `Session` with its own event tap. Built from Kit's `LiveComposition` (which reads the API key
/// only if the Keychain says one exists, and keeps the monthly spend ledger), with the app's long-lived
/// transcriber and speaker, an event tap for the chosen talk key (a short tap on it calls `onTalkTap`
/// instead of talking: `TalkTapInputMonitor`; user activity held back around a confirmation), replies
/// only written on screen unless the owner asked for spoken ones, the confirmation
/// profile (in the policy), the user's monthly cap, and the app's overlays, which Kit clears from every point
/// before it hit-tests it.
@MainActor
final class LiveSessionHandle: SessionDriving {
    let session: Session
    let keyStatus: APIKeyStatus

    init(
        configuration: SessionConfiguration, confirmer: ConfirmationAsking, transcriber: BlendedTranscriber,
        speaker: SpeechSynthesizing, quiet: ConfirmationQuietWindow, overlays: any OverlayClearing,
        workArea: @escaping @Sendable (WorkArea) -> Void, ownerPreferences: OwnerPreferences, ownMenu: OwnMenu, cutReply: CutReply, helpOnScreen: HelpOnScreen,
        pace: PaceInUse, alertChoices: AlertChoices, onTalkTap: @escaping @Sendable () -> Void
    ) {
        var composition = LiveComposition.makeDependencies(
            confirmer: confirmer, policy: configuration.policy, pointerMotion: { pace.motion }
        )
        composition.dependencies.input = TalkTapInputMonitor(
            inner: EventTapMonitor(talkKeyCode: configuration.talkKeyCode), quiet: quiet, onTap: onTalkTap
        )
        composition.dependencies.transcriber = transcriber
        // Off (the default): replies are only written; Kit then speaks, mutes the microphone and waits for its
        // own echo only for an alert, if those are spoken, or a text the owner asked to hear.
        composition.dependencies.spokenReplies = configuration.spokenReplies
        composition.dependencies.speaker = speaker
        composition.dependencies.monthlyCapUSD = configuration.monthlyCapUSD
        composition.dependencies.quickReaction = configuration.quickReaction
        composition.dependencies.overlays = overlays
        composition.dependencies.workArea = workArea
        composition.dependencies.ownerPreferences = ownerPreferences
        composition.dependencies.ownMenuIsInUse = { ownMenu.isInUse }
        composition.dependencies.replyIsCut = { cutReply.isOnBar }
        composition.dependencies.helpIsUp = { helpOnScreen.isUp }
        composition.dependencies.keepsAlerts = true
        // The same as for a click that is needed, and the same switch.
        composition.dependencies.alertSound = { if alertChoices.isSoundOn { Task { @MainActor in AlertSound.play() } } }
        composition.dependencies.alertRing = AlertRing(milliseconds: AlertSound.ringMs, isOn: { alertChoices.isSoundOn }) { Task { @MainActor in AlertSound.playRing() } }
        composition.dependencies.speaksAlerts = { alertChoices.isVoiceOn }
        // Tells the owner's voice from the others: one for the process, so its model stays loaded when the session is rebuilt.
        composition.dependencies.speakerIdentifier = LiveComposition.speakerIdentifier
        keyStatus = composition.keyStatus
        session = Session(deps: composition.dependencies, mode: configuration.mode, limits: configuration.limits)
    }

    var events: AsyncStream<SessionEvent> { session.events }

    var backgroundTaskCount: Int { session.backgroundTaskCount }

    var backgroundTasks: [BackgroundTaskSummary] { session.backgroundTasks }

    func stopBackgroundTask(_ id: UUID) { session.stopBackgroundTask(id) }

    var monthlySpend: MonthlySpend? { session.monthlySpend }

    /// Starts the event tap. `EventTapMonitor` itself refuses (without prompting) when neither
    /// Accessibility nor Input Monitoring is granted; the coordinator only calls this with Accessibility.
    func start(preparingVoice: Bool) throws {
        try session.start(preparingVoice: preparingVoice)
    }

    func handle(utterance: String) async {
        await session.handle(utterance: utterance)
    }

    func cancel() {
        session.cancel()
    }

    /// Kit's `stop()`: cancels the turn, stops the event tap, finishes `events`; the session can never start
    /// another turn.
    func shutdown() {
        session.stop()
    }

    /// The same for a settings change: a running turn ends with Kit's written line first.
    func stopForSettingsChange() {
        session.stopForSettingsChange()
    }

    /// Kit's switch: on throws a readable error (the status becomes `.failed`, unless it is `ContinuousListeningWaiting`), off releases
    /// the microphone.
    func setContinuousListening(_ on: Bool) async throws {
        try await session.setContinuousListening(on)
    }

    // The live board (Kit's `Session+Board`).

    func drawOnBoard() { session.drawOnBoard() }

    func stopDrawing() { session.stopDrawing() }

    func undoOnBoard() { session.undoOnBoard() }

    func closeBoard() { session.closeBoard() }

    var openBoard: BoardStatus? { session.openBoard }

    func keepBoard(_ board: BoardStatus) { session.keepBoard(board) }

    func handOver(to mode: ExecutionMode) -> KeptWork { session.handOver(to: mode) }

    func keep(_ work: KeptWork) { session.keep(work) }

    // The standing alerts (Kit's `Session+Alerts`).

    var alerts: [AlertSummary] { session.alerts }

    func removeAlert(_ id: Int) { session.removeAlert(id) }

    func showHelp() { session.showHelp() }

    func removeAllAlerts() { session.removeAllAlerts() }

    // Who is speaking (Kit's `Session+Speaker`). The download is asked for by `OwnerVoiceModel.startDownload()` only.

    var voiceState: OwnerVoiceState { session.voiceState }

    func setOnlyOwner(_ on: Bool, restoring: Bool) -> Bool {
        session.setOnlyOwner(on, restoring: restoring)
    }

    func downloadVoiceModel(progress: @escaping @Sendable (Double) -> Void) async throws {
        try await session.downloadVoiceModel(progress: progress)
    }

    func forgetVoice() throws {
        try session.forgetVoice()
    }

    func beginVoiceEnrolment() -> AsyncStream<VoiceEnrolmentEvent> {
        session.beginVoiceEnrolment()
    }

    func endVoiceEnrolment() async {
        await session.endVoiceEnrolment()
    }
}

/// The small listening model, from Kit's `LiveComposition`. `prepare()` is the only download, and
/// `ContinuousListeningModel` calls it only from the sheet's «Scarica e attiva».
@MainActor
final class LiveListeningModel: ListeningModelPreparing {
    var isModelOnDisk: Bool { LiveComposition.isContinuousListeningModelOnDisk }
    var downloadDescription: String { LiveComposition.continuousListeningDownloadDescription }

    func prepare() async throws {
        try await LiveComposition.prepareContinuousListening()
    }
}

/// Lets the session's event tap (built before the model) reach the continuous-listening switch.
@MainActor
final class TalkTapTarget {
    var action: (() -> Void)?
}
