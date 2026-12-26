// OnlySkyAppCore — continuous listening (no wake word): the owner flips a switch (menu «Ascolto continuo»,
// or a tap on the talk key) and OnlySky stays listening until it is switched off. Kit keeps what is for OnlySky
// (requests and chat), asks Claude about the doubtful sentences and drops the rest on the Mac; risky actions
// still wait for the owner's click.
//
// • First activation: an explanation sheet that must be accepted once (`continuousListeningExplainedNow`).
//   Whenever the small listening model is not on disk, the sheet is shown again and its button becomes
//   «Scarica e attiva»: the model is downloaded only from that click, never otherwise.
// • Off at every launch, unless «Riattiva l'ascolto continuo all'avvio» is on AND the sheet was accepted AND
//   the model is on disk (`shouldActivateAtLaunch`).
// • The explanation changed on what leaves the Mac: an owner who accepted the previous one (`continuousListeningExplained`)
//   sees the new one once. Their listening still resumes at launch, with the sheet as an update beside it
//   («Ho capito», or «Spegni l'ascolto continuo»; closed without an answer, it shows again next time).
// • A rebuilt session gets the current on/off state again (`sessionBuilt`).
// • Those two automatic switch-ons wait for the session's voice (`voiceChanged`): Kit refuses while the
//   speech model is still loading, which at launch it nearly always is. The voice unavailable stops the wait
//   (unchecked, reason shown, no retry). Nothing within `voiceWaitLimit` is said (unchecked too), and listening
//   still goes on as soon as the voice is ready, unless it was switched off meanwhile. A
//   switch-on by the owner asks at once (Kit explains if the voice is not ready).
// • A microphone that is not there (yet), or that goes, is no failure: Kit takes it back when it can, and meanwhile the switch stays
//   checked, on its way.
// • Off is immediate in the UI; a failure (from the session's call or Kit's report) is shown with its reason,
//   unchecks the switch and is never retried by itself; Kit turning it off by itself («smetti di ascoltare»,
//   double Esc) unchecks it too, also while the microphone is coming back. The kill switch also ends a switch-on that
//   is only waiting for its session: a rebuilt session never brings it back.
import Combine
import Foundation
import OnlySkyContract
import OnlySkyKit

/// Kit's `ContinuousListeningStatus`, as the app needs it.
public enum ListeningSwitchStatus: Equatable, Sendable {
    case off, starting, on
    case failed(String)

    public init(_ status: ContinuousListeningStatus) {
        switch status {
        case .off: self = .off
        case .starting: self = .starting
        case .on: self = .on
        case .failed(let reason): self = .failed(reason)
        }
    }
}

/// The session's switch (Kit's `Session.setContinuousListening(_:)`).
@MainActor
public protocol ContinuousListeningDriving: AnyObject {
    func setContinuousListening(_ on: Bool) async throws
}

/// The small model continuous listening needs (Kit's `LiveComposition`): whether it is on disk, what its
/// download is, and the explicit download.
@MainActor
public protocol ListeningModelPreparing: AnyObject {
    var isModelOnDisk: Bool { get }
    var downloadDescription: String { get }
    func prepare() async throws
}

@MainActor
public final class ContinuousListeningModel: ObservableObject {
    /// The explanation: the activation sheet, shown until accepted once and again whenever the model is missing; or
    /// the update for an owner whose listening is on and who accepted only the previous text.
    public struct Sheet: Equatable, Sendable {
        public enum Phase: Equatable, Sendable {
            case asking, downloading
            case failed(String)
        }

        public enum Purpose: Equatable, Sendable {
            case activation, update
        }

        public var purpose: Purpose = .activation
        public var needsDownload: Bool
        /// Kit's description of the download, when one is needed.
        public var downloadDescription: String?
        public var phase: Phase

        public var title: String {
            purpose == .update ? ContinuousListeningModel.updateTitle : ContinuousListeningModel.sheetTitle
        }

        /// The second button (`declineSheet`).
        public var cancelTitle: String {
            purpose == .update ? ContinuousListeningModel.switchOffTitle : ContinuousListeningModel.cancelTitle
        }

        public var confirmTitle: String {
            if purpose == .update { return ContinuousListeningModel.understoodTitle }
            if case .failed = phase { return ContinuousListeningModel.retryTitle }
            return needsDownload ? ContinuousListeningModel.downloadAndActivateTitle : ContinuousListeningModel.activateTitle
        }
    }

    // MARK: Texts

    public nonisolated static var sheetTitle: String { tr("Attivare l'ascolto continuo?", "Turn on continuous listening?") }
    public nonisolated static var windowTitle: String { tr("OnlySky — ascolto continuo", "OnlySky — Continuous Listening") }
    public nonisolated static var updateTitle: String { tr("Ascolto continuo: cosa è cambiato", "Continuous listening: what’s changed") }
    public nonisolated static var understoodTitle: String { tr("Ho capito", "Got It") }
    public nonisolated static var switchOffTitle: String { tr("Spegni l'ascolto continuo", "Turn Off Continuous Listening") }
    public nonisolated static var activateTitle: String { tr("Attiva", "Turn On") }
    public nonisolated static var downloadAndActivateTitle: String { tr("Scarica e attiva", "Download and Turn On") }
    public nonisolated static var retryTitle: String { tr("Riprova", "Try Again") }
    public nonisolated static var cancelTitle: String { tr("Annulla", "Cancel") }
    public static var downloadingText: String { tr("Scarico il modello di ascolto…", "Downloading the listening model…") }
    public static var downloadFailedPrefix: String { tr("Download non riuscito: ", "Download failed: ") }
    public static var noSessionText: String { tr("Sessione non pronta: riprova tra un attimo", "OnlySky isn’t ready yet: try again in a moment") }
    /// An automatic switch-on that could not wait for the voice any longer.
    public static var notStartedPrefix: String { tr("Ascolto continuo non avviato: ", "Continuous listening didn’t start: ") }
    public static var voiceNotReadyText: String {
        tr("Ascolto continuo: la voce non è ancora pronta, parte appena lo è", "Continuous listening: voice isn’t ready yet, it starts as soon as it is")
    }
    /// An automatic switch-on that waits longer than this for the session's voice says so.
    public static let voiceWaitLimit: TimeInterval = 60
    public static var relaunchTitle: String { tr("Riattiva l'ascolto continuo all'avvio", "Turn continuous listening back on at launch") }
    public static var settingsSectionTitle: String { tr("Ascolto continuo", "Continuous listening") }
    /// The line under «Riattiva l'ascolto continuo all'avvio» (how to toggle it is in the menu).
    public static var settingsCaption: String {
        tr(
            "All'avvio OnlySky torna subito in ascolto. Le azioni importanti aspettano sempre il tuo clic.",
            "OnlySky starts listening as soon as it opens. Important actions always wait for your click."
        )
    }

    /// The sheet's lines; `talkKey` is the talk key's name («⌥ Opzione destro»). When what leaves the Mac changes
    /// here, use a new `continuousListeningExplainedNow` key, so that every owner reads it once.
    public static func explanation(talkKey: String) -> [String] {
        [
            tr(
                "Il microfono resta aperto: il pallino arancione di macOS resta acceso.",
                "The microphone stays on, and so does the orange dot that macOS shows in the menu bar."
            ),
            tr(
                "Puoi chiedere un'azione o fare due chiacchiere, e cambiare idea mentre lavora: «lascia stare, apri Spotify».",
                "You can ask for something to be done or just chat, and change your mind while it works: “never mind, open Spotify”."
            ),
            tr("L'audio non lascia il Mac: la voce viene trascritta qui.", "Audio never leaves your Mac: your voice is turned into text here."),
            tr(
                "Quando parli con OnlySky, il testo della frase va a Claude se serve per risponderti o agire.",
                "When you talk to OnlySky, the text of what you said goes to Claude if that’s needed to answer you or to act."
            ),
            tr(
                "Se una frase potrebbe essere per OnlySky, il testo va a Claude per capirlo, con gli ultimi scambi: al massimo 20 al minuto. Tutte le altre restano sul Mac.",
                "When something you say might be meant for OnlySky, its text goes to Claude to find out, along with your last few exchanges: at most 20 times a minute. Everything else stays on your Mac."
            ),
            tr(
                "OnlySky può sbagliarsi: anche video, chiamate e altre persone possono sembrare una richiesta.",
                "OnlySky can get it wrong: videos, calls, and other people can sound like a request too."
            ),
            tr(
                "Le azioni rischiose aspettano sempre il tuo clic: la voce non approva mai.",
                "Risky actions always wait for your click: your voice never approves them."
            ),
            tr(
                "Per spegnerlo: il menu di OnlySky, un tocco su \(talkKey), «smetti di ascoltare» o Esc due volte.",
                "To turn it off, use the OnlySky menu, tap \(talkKey), say “stop listening”, or press Esc twice."
            ),
        ]
    }

    /// Resume at launch only with the setting on, the sheet accepted and the model on disk.
    public static func shouldActivateAtLaunch(relaunch: Bool, explained: Bool, modelOnDisk: Bool) -> Bool {
        relaunch && explained && modelOnDisk
    }

    // MARK: State

    @Published public private(set) var status: ListeningSwitchStatus = .off
    @Published public private(set) var sheet: Sheet?
    @Published public private(set) var relaunchAtLaunch: Bool
    /// The current explanation was accepted.
    public private(set) var explained: Bool
    /// This one or the previous one: enough to resume at launch.
    private var explainedBefore: Bool

    /// The menu's checkmark: on, or on its way.
    public var isChecked: Bool { status == .on || status == .starting }

    private let store: PreferenceStoring
    private let preparer: ListeningModelPreparing
    private let scheduler: Scheduling
    private let session: @MainActor () -> ContinuousListeningDriving?
    /// The owner wants it on (re-applied to a rebuilt session).
    private var wantsOn = false
    /// The session was asked to switch on and has not said that it began: an «off» of its is from before that.
    private var isAsking = false
    /// Kit opened the microphone by itself (a dictation, the live board, a voice to learn) and gives it back: shown on, and no choice of the owner's.
    private var isBorrowed = false
    /// The session is being told to switch off: what it says meanwhile is from before.
    private var isTurningOff = false
    /// Bumped by every switch on/off: a late answer to an older call is ignored.
    private var generation = 0
    private var downloadToken = 0
    private var downloadTask: Task<Void, Never>?
    private var lastBuildCount: Int?
    /// An automatic switch-on (launch, rebuild) waiting for the session's voice, and its time limit.
    private var awaitingVoice = false
    private var voiceWait: ScheduledWork?

    /// `session`: the current session (the coordinator's), if any.
    public init(
        store: PreferenceStoring, preparer: ListeningModelPreparing, scheduler: Scheduling,
        session: @escaping @MainActor () -> ContinuousListeningDriving?
    ) {
        self.store = store
        self.preparer = preparer
        self.scheduler = scheduler
        self.session = session
        let current = store.object(forKey: PreferenceKey.continuousListeningExplainedNow) as? Bool ?? false
        explained = current
        explainedBefore = current || store.object(forKey: PreferenceKey.continuousListeningExplained) as? Bool ?? false
        relaunchAtLaunch = store.object(forKey: PreferenceKey.continuousListeningRelaunch) as? Bool ?? false
    }

    // MARK: Owner actions (each from a genuine click or the physical talk key)

    /// Menu item or talk-key tap.
    public func toggle() {
        if isChecked { turnOff() } else { requestOn() }
    }

    /// On, through the sheet when it was never accepted or the model is missing.
    public func requestOn() {
        guard !isChecked, sheet == nil else { return }
        // Still coming (`voiceNotReadyText`): asked now, the session would only refuse.
        guard !awaitingVoice else { return waitForVoice() }
        let onDisk = preparer.isModelOnDisk
        if explained && onDisk {
            activate()
        } else {
            sheet = Sheet(needsDownload: !onDisk, downloadDescription: onDisk ? nil : preparer.downloadDescription, phase: .asking)
        }
    }

    /// «Attiva» / «Scarica e attiva» / «Riprova»: the only place the model is downloaded. «Ho capito» (the update):
    /// the text was read, listening stays as it is.
    public func confirmSheet() {
        guard let current = sheet, current.phase != .downloading else { return }
        markExplained()
        if current.purpose == .update {
            sheet = nil
            return
        }
        guard current.needsDownload, !preparer.isModelOnDisk else {
            sheet = nil
            activate()
            return
        }
        sheet?.phase = .downloading
        downloadToken += 1
        let token = downloadToken
        downloadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await preparer.prepare()
                guard token == downloadToken, sheet?.phase == .downloading else { return }
                sheet = nil
                activate()
            } catch {
                guard token == downloadToken, sheet != nil else { return }
                sheet?.phase = .failed(Self.message(of: error))
            }
        }
    }

    /// The second button: «Annulla», or, on the update, «Spegni l'ascolto continuo».
    public func declineSheet() {
        if sheet?.purpose == .update { turnOff() } else { cancelSheet() }
    }

    /// «Annulla» (also while downloading: a late result is ignored), or the window closed without an answer (the
    /// update then leaves listening on).
    public func cancelSheet() {
        downloadToken += 1
        downloadTask?.cancel()
        downloadTask = nil
        sheet = nil
    }

    /// Off at once; the session is told after.
    public func turnOff() {
        wantsOn = false
        isAsking = false
        isBorrowed = false
        stopWaitingForVoice()
        dropUpdateSheet()
        generation += 1
        status = .off
        guard let session = session() else { return }
        isTurningOff = true
        let current = generation
        Task { @MainActor [weak self] in
            try? await session.setContinuousListening(false)
            if let self, current == generation { isTurningOff = false }
        }
    }

    public func setRelaunchAtLaunch(_ on: Bool) {
        guard on != relaunchAtLaunch else { return }
        relaunchAtLaunch = on
        store.set(on, forKey: PreferenceKey.continuousListeningRelaunch)
    }

    // MARK: Host events

    /// The sheet's one stored text, Kit's, is asked for again.
    public func languageChanged() {
        if sheet?.downloadDescription != nil { sheet?.downloadDescription = preparer.downloadDescription }
    }

    /// After the first session was built at launch: on its way, once the session's voice is ready.
    public func launch() {
        guard Self.shouldActivateAtLaunch(relaunch: relaunchAtLaunch, explained: explainedBefore, modelOnDisk: preparer.isModelOnDisk) else { return }
        waitForVoice()
        if !explained { sheet = Sheet(purpose: .update, needsDownload: false, phase: .asking) }
    }

    /// A new session replaced the old one: it starts off, so give it the owner's choice again once its
    /// voice is ready.
    public func sessionBuilt() {
        isTurningOff = false
        if isBorrowed {
            isBorrowed = false
            status = .off
        }
        guard wantsOn else { return }
        waitForVoice()
    }

    /// The current session's voice (`SessionEvent.voice`): a waiting switch-on goes ahead when it is ready,
    /// and stops at once when it is unavailable.
    public func voiceChanged(_ voice: VoiceStatus) {
        guard awaitingVoice else { return }
        switch voice {
        case .preparing: return
        case .ready: activate()
        case .unavailable(let reason): fail(Self.notStartedPrefix + reason)
        }
    }

    /// `sessionBuilt()` once per new `SessionCoordinator.buildCount`.
    public func sessionBuiltIfNew(buildCount: Int) {
        guard buildCount != lastBuildCount else { return }
        lastBuildCount = buildCount
        sessionBuilt()
    }

    /// Double Esc (`SessionEvent.killSwitch`): off, whatever was on its way, and no rebuilt session gets it again.
    public func killSwitch() {
        if wantsOn { turnOff() }
    }

    /// Kit's report (`SessionEvent.continuousListening`).
    public func apply(_ reported: ListeningSwitchStatus) {
        switch reported {
        case .off:
            // A session's word from before it was asked to switch on is not the owner's choice. Every later one is, also while the
            // microphone is coming back.
            guard !isAsking, !awaitingVoice else { return }
            wantsOn = false
            isBorrowed = false
            dropUpdateSheet()
            status = .off
        case .starting:
            if !wantsOn {
                guard !isTurningOff else { return }
                isBorrowed = true
            }
            isAsking = false
            status = .starting
        case .on:
            guard wantsOn || isBorrowed else { return }
            isAsking = false
            status = .on
        case .failed(let reason):
            fail(reason)
        }
    }

    // MARK: Private

    private func waitForVoice() {
        wantsOn = true
        isAsking = false
        (isBorrowed, isTurningOff) = (false, false)
        stopWaitingForVoice()
        awaitingVoice = true
        voiceWait = scheduler.schedule(after: Self.voiceWaitLimit) { [weak self] in
            guard let self, awaitingVoice else { return }
            status = .failed(Self.voiceNotReadyText)
        }
        generation += 1
        status = .starting
    }

    private func stopWaitingForVoice() {
        awaitingVoice = false
        voiceWait?.cancel()
        voiceWait = nil
    }

    private func activate() {
        stopWaitingForVoice()
        guard let session = session() else {
            fail(Self.noSessionText)
            return
        }
        wantsOn = true
        isAsking = true
        (isBorrowed, isTurningOff) = (false, false)
        generation += 1
        let current = generation
        status = .starting
        Task { @MainActor [weak self] in
            do {
                try await session.setContinuousListening(true)
                guard let self, current == generation, status == .starting else { return }
                isAsking = false
                status = .on
            } catch is ContinuousListeningWaiting {
                // No microphone there: Kit keeps trying, and says when it is on.
                guard let self, current == generation else { return }
                isAsking = false
            } catch {
                guard let self, current == generation else { return }
                fail(Self.message(of: error))
            }
        }
    }

    /// Shown, unchecked, never retried by itself.
    private func fail(_ reason: String) {
        wantsOn = false
        isAsking = false
        isBorrowed = false
        stopWaitingForVoice()
        dropUpdateSheet()
        generation += 1
        status = .failed(reason)
    }

    /// Listening is off: the update has nothing to say (switching it on again shows the usual sheet).
    private func dropUpdateSheet() {
        if sheet?.purpose == .update { sheet = nil }
    }

    private func markExplained() {
        guard !explained else { return }
        explained = true
        explainedBefore = true
        store.set(true, forKey: PreferenceKey.continuousListeningExplainedNow)
    }

    private static func message(of error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? (error as NSError).localizedDescription
    }
}
