// OnlySkyAppCore — owns the app's `Session`: builds it from the settings, starts its input monitor only
// when Accessibility is granted, rebuilds it when the settings or the key change, and forwards its events.
//
// Voice: the session is started with `preparingVoice: true` only once the app's own preparation succeeded,
// so Kit never starts the ~480 MB download by itself; until then the talk key reports "voce in preparazione"
// and typed commands work. A session exists even without Accessibility, for typed (dry-run) commands.
//
// Settings changes: a session cannot change its configuration in place, so it is replaced, and replacing it
// ends its turn and its background task (Claude Code; Kit's `hasBackgroundTask` says whether one runs, also
// under a turn, when the state is not `.background`).
//  • A less permissive change or a key change replaces it at once, whatever is running.
//  • Any other change replaces it after `rebuildDelay`. It waits only for a background task (until the session
//    is idle without one: the running session is already at least as strict), with one notice. It does not
//    wait for a running turn: that turn is cut too.
// A cut turn ends with Kit's written line (`Session.stopForSettingsChange`: «Impostazioni cambiate: mi
// fermo.»), and a stopped background task is said in a notice. `modeStatus` shows the running session's
// mode, with a requested one as pending.
//
// Events reach the host one session at a time (`EventFeed`): the old session's until its stream finishes, so
// the line is seen; then `onSessionShown`, when the host resets its overlays; then the new session's, held
// back until then. An old session that does not finish within `farewellLimit` is given up on (nothing more of
// it is shown) and the coordinator says the line itself. Quitting (`shutdown`) shows nothing more.
//
// Monthly spend: `spendStatus` holds Kit's `monthlySpend` (a small file read), refreshed when a session is
// built, after every turn (`finished`) and when the host asks (the menu opens) — not on every event.
import Combine
import Foundation
import OnlySkyContract
import OnlySkyKit

/// What the coordinator needs from a session (the app wraps `Session` and its input monitor). Its
/// continuous-listening switch is driven by `ContinuousListeningModel`, the owner's voice by `OwnerVoiceModel`.
@MainActor
public protocol SessionDriving: ContinuousListeningDriving, OwnerVoiceDriving, BoardDriving {
    var events: AsyncStream<SessionEvent> { get }
    func start(preparingVoice: Bool) throws
    func handle(utterance: String) async
    func cancel()
    /// Kit's `Session.hasBackgroundTask`: a background task is running, whatever the session state.
    var hasBackgroundTask: Bool { get }
    /// Kit's `Session.monthlySpend`: this month's API spend against the cap; nil without a ledger. Reads a file.
    var monthlySpend: MonthlySpend? { get }
    /// Ends the session for good (Kit's `Session.stop()`): cancels the running turn, stops the input
    /// monitor, finishes `events`; it can never start another turn.
    func shutdown()
    /// The same for a settings change (Kit's `Session.stopForSettingsChange()`): a running turn ends with
    /// `Session.settingsChangedLine` as its written reply, and `events` finishes after it. Never `cancel()`
    /// first: the first reason wins.
    func stopForSettingsChange()
    /// The live board as it is now (Kit's `Session.openBoard`); nil: closed.
    var openBoard: BoardStatus? { get }
    /// The board of the session this one takes the place of (Kit's `Session.keepBoard(_:)`): it stays, and does not listen.
    func keepBoard(_ board: BoardStatus)
}

/// What the bar says when a new session takes over. Which one it is, not its words: they follow the interface's language.
private enum Notice {
    case backgroundInterrupted, turnAndBackgroundInterrupted, turnInterrupted, actActivated

    @MainActor
    var text: String {
        switch self {
        case .backgroundInterrupted: SessionCoordinator.backgroundInterruptedNotice
        case .turnAndBackgroundInterrupted: SessionCoordinator.turnAndBackgroundInterruptedNotice
        case .turnInterrupted: Session.settingsChangedLine
        case .actActivated: SessionCoordinator.actActivatedNotice
        }
    }
}

/// One session's events on their way to the host. Only the oldest feed delivers.
@MainActor
private final class EventFeed {
    let events: AsyncStream<SessionEvent>
    let configuration: SessionConfiguration
    /// Said once this session is shown.
    var notice: Notice?
    /// Another session has taken this one's place: only the end of its turn is still to be shown.
    var isRetired = false
    /// The cut turn's line has reached the host.
    var saidWhy = false
    /// Finished, or given up on: nothing more of it reaches the host.
    var isOver = false
    var pump: Task<Void, Never>?
    var limit: ScheduledWork?

    init(events: AsyncStream<SessionEvent>, configuration: SessionConfiguration, notice: Notice?) {
        self.events = events
        self.configuration = configuration
        self.notice = notice
    }

    func close() {
        isOver = true
        limit?.cancel()
        limit = nil
        pump?.cancel()
    }
}

@MainActor
public final class SessionCoordinator {
    public typealias Factory = @MainActor (SessionConfiguration) -> SessionDriving

    /// More permissive settings changes are coalesced (a stepper held down) before the session is rebuilt;
    /// less permissive ones (`SessionConfiguration.isLessPermissive`) apply at once.
    public static let rebuildDelay: TimeInterval = 0.3
    /// The longest a replaced session may go on showing the end of its turn, and the new one be held back.
    public static let farewellLimit: TimeInterval = 2
    public static var backgroundInterruptedNotice: String {
        tr("Compito in background interrotto dal cambio di impostazioni", "Background task stopped by the change of settings")
    }
    /// The same change cut a turn too: this notice takes the place of the turn's line, so it repeats it.
    public static var turnAndBackgroundInterruptedNotice: String {
        Session.settingsChangedLine + tr(" Interrotto anche il compito in background.", " The background task stopped too.")
    }
    public static var rebuildDeferredNotice: String {
        tr("Nuove impostazioni attive al termine del compito in background", "The new settings take effect when the background task ends")
    }
    /// A switch to «agisci» that waited for a background task took effect (the user may have asked long ago).
    public static var actActivatedNotice: String { tr("Modalità Azione attiva", "Act is on") }

    public private(set) var session: SessionDriving?
    public private(set) var configuration: SessionConfiguration?
    /// The input monitor (talk key, double Escape, user activity) is running.
    public private(set) var isListening = false
    /// Why the input monitor could not start, if it failed.
    public var startError: String? { startFailure.map { ($0 as? LocalizedError)?.errorDescription ?? ($0 as NSError).localizedDescription } }
    private var startFailure: Error?
    /// How many sessions were built.
    public private(set) var buildCount = 0
    /// The current session has a background task (Kit's `hasBackgroundTask`).
    public var isBackgroundTaskRunning: Bool { session?.hasBackgroundTask ?? false }
    /// A permissive change is waiting for the background task to end.
    public private(set) var isWaitingForBackgroundTask = false {
        didSet {
            guard isWaitingForBackgroundTask != oldValue else { return }
            updateModeStatus()
            onStatusChange?()
        }
    }
    /// The mode to show: the running session's, with a requested one as pending.
    public let modeStatus = ModeStatus()
    /// This month's API spend for the "Spesa" menu row.
    public let spendStatus = SpendStatus()

    public var onEvent: ((SessionEvent) -> Void)?
    /// A session's events start now (its configuration): the previous one's last event was delivered, none of
    /// its own yet. The host resets its overlays here. Called once per build, the first included, unless the
    /// app quits first.
    public var onSessionShown: ((SessionConfiguration) -> Void)?
    /// A session was built and does not listen yet: who may command is set here, before anything can be heard.
    public var onSessionBuilt: ((SessionDriving) -> Void)?
    /// The session is about to be replaced (or the app quits): its state can still be read, its events may be late.
    public var onSessionEnding: ((SessionDriving) -> Void)?
    /// Called after every (re)build and every change of `isListening`.
    public var onStatusChange: (() -> Void)?
    /// A one-line message for the bar.
    public var onNotice: ((String) -> Void)?

    private let settings: SettingsModel
    private let voice: VoicePreparationModel
    private let permissions: PermissionChecking
    private let scheduler: Scheduling
    private let approval: ApprovalModel?
    private let factory: Factory
    /// Oldest first: the replaced sessions still ending, then the current one.
    private var feeds: [EventFeed] = []
    private var pendingRebuild: ScheduledWork?
    private var subscriptions: Set<AnyCancellable> = []

    /// `approval`: its pending request (if any) is denied and dismissed whenever the session is replaced.
    public init(
        settings: SettingsModel, voice: VoicePreparationModel, permissions: PermissionChecking,
        scheduler: Scheduling, approval: ApprovalModel? = nil, factory: @escaping Factory
    ) {
        self.settings = settings
        self.voice = voice
        self.permissions = permissions
        self.scheduler = scheduler
        self.approval = approval
        self.factory = factory
    }

    /// Builds the session, starts it if Accessibility is granted, and prepares the voice only if a previous
    /// launch already did (from cache).
    public func launch() {
        settings.changes
            .sink { [weak self] in self?.settingsChanged() }
            .store(in: &subscriptions)
        voice.$phase
            .dropFirst()   // already ready at launch → `build()` starts with preparingVoice: true itself
            .removeDuplicates()
            .sink { [weak self] phase in
                guard phase == .ready else { return }
                // `@Published` emits before the value is stored: act on the next turn of the main actor.
                Task { @MainActor [weak self] in self?.voiceBecameReady() }
            }
            .store(in: &subscriptions)
        build()
        voice.launch()
    }

    /// Re-checks Accessibility (onboarding polling, menu opening): starts the session once it is granted.
    public func permissionsMayHaveChanged() {
        guard !isListening else { return }
        startIfAllowed()
    }

    /// Rebuilds at once (the API key was saved or removed, or a less permissive change), even if that stops a
    /// turn (it ends with its line) or a background task — then the bar says so.
    public func rebuild() {
        pendingRebuild?.cancel()
        pendingRebuild = nil
        isWaitingForBackgroundTask = false
        build(notice: isBackgroundTaskRunning ? .backgroundInterrupted : nil)
    }

    /// A typed command: runs like a spoken one, without microphone and transcription.
    public func submit(typed text: String) {
        let utterance = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !utterance.isEmpty, let session else { return }
        Task { @MainActor in await session.handle(utterance: utterance) }
    }

    /// Stops the current turn (menu "Ferma").
    public func cancelTurn() {
        session?.cancel()
    }

    /// Reads this month's spend again (the menu is opening).
    public func refreshMonthlySpend() {
        spendStatus.update(session?.monthlySpend)
    }

    public func shutdown() {
        pendingRebuild?.cancel()
        pendingRebuild = nil
        isWaitingForBackgroundTask = false
        feeds.forEach { $0.close() }
        feeds = []
        // The session's confirmation must not survive it (nor wait for its cancellation to propagate).
        approval?.denyPending()
        if let session { onSessionEnding?(session) }
        session?.shutdown()
        session = nil
        setListening(false)
        subscriptions.removeAll()
    }

    // MARK: - Private

    /// Back to what is running → nothing to rebuild (a waiting or debounced rebuild is dropped); less
    /// permissive than the running session → stop its turn and rebuild now; otherwise debounce.
    private func settingsChanged() {
        if let current = configuration, settings.configuration == current {
            pendingRebuild?.cancel()
            pendingRebuild = nil
            isWaitingForBackgroundTask = false
        } else if let current = configuration, settings.configuration.isLessPermissive(than: current) {
            rebuild()
        } else {
            scheduleRebuild()
        }
        updateModeStatus()
    }

    private func scheduleRebuild() {
        pendingRebuild?.cancel()
        pendingRebuild = scheduler.schedule(after: Self.rebuildDelay) { [weak self] in
            guard let self else { return }
            pendingRebuild = nil
            if isBackgroundTaskRunning {
                if !isWaitingForBackgroundTask { onNotice?(Self.rebuildDeferredNotice) }
                isWaitingForBackgroundTask = true
            } else {
                build()
            }
        }
    }

    /// A waiting rebuild runs once the session is idle with no background task left (after the event was
    /// forwarded, so the host sees the old session's last state first). Not mid-turn: the task may end
    /// while a turn runs, and that turn is not cut short.
    private func observe(_ event: SessionEvent, from feed: EventFeed) {
        if case .finished = event { refreshMonthlySpend() }
        guard !feed.isRetired, isWaitingForBackgroundTask, case .state(.idle) = event, !isBackgroundTaskRunning else { return }
        isWaitingForBackgroundTask = false
        let activatesAct = configuration?.mode != .act && settings.configuration.mode == .act
        build(notice: activatesAct ? .actActivated : nil)
    }

    private func updateModeStatus() {
        modeStatus.update(ModeDisplay(
            running: configuration?.mode, desired: settings.mode, waitingForBackgroundTask: isWaitingForBackgroundTask
        ))
    }

    /// `notice`: said once the new session is shown (never over the old one's last words).
    private func build(notice: Notice? = nil) {
        let board = session?.openBoard
        retireSession()
        let configuration = settings.configuration
        let session = factory(configuration)
        if let board { session.keepBoard(board) }
        self.session = session
        self.configuration = configuration
        buildCount += 1
        onSessionBuilt?(session)
        let feed = EventFeed(events: session.events, configuration: configuration, notice: notice)
        feeds.append(feed)
        startIfAllowed()
        updateModeStatus()
        refreshMonthlySpend()
        onStatusChange?()
        if feeds.first === feed { deliver(feed) }
    }

    /// The current session goes, because the settings changed: its turn ends now, its last events are still
    /// delivered (`feeds`).
    private func retireSession() {
        guard let old = session else { return }
        onSessionEnding?(old)
        // The session first, so its turn ends with the line, not as a confirmation the owner refused.
        old.stopForSettingsChange()
        // Its confirmation must not survive it (nor wait for its cancellation to propagate).
        approval?.denyPending()
        if let feed = feeds.last {
            feed.isRetired = true
            if feeds.first === feed { limitFarewell(of: feed) }
        }
        session = nil
        setListening(false)
    }

    // MARK: Events, one session at a time

    /// The host goes over to `feed`'s session and gets its events until its stream finishes.
    private func deliver(_ feed: EventFeed) {
        if feed.isRetired { limitFarewell(of: feed) }
        onSessionShown?(feed.configuration)
        if let notice = feed.notice { onNotice?(notice.text) }
        let events = feed.events
        feed.pump = Task { @MainActor [weak self] in
            for await event in events {
                guard !feed.isOver else { return }
                self?.forward(event, from: feed)
            }
            self?.end(feed, gaveUp: false)
        }
    }

    private func forward(_ event: SessionEvent, from feed: EventFeed) {
        if feed.isRetired {
            switch event {
            case .voice, .continuousListening, .voiceState:
                // Its microphone closing is not the owner's choice: the new session gets that (and its own voice), and who
                // may command (read before it was replaced).
                return
            case .spoke(let line) where Self.isSettingsChangedLine(line):
                feed.saidWhy = true
            default:
                break
            }
        }
        onEvent?(event)
        observe(event, from: feed)
    }

    /// Kit's line, in whichever language it was said: the interface's may have changed since.
    private static func isSettingsChangedLine(_ line: String) -> Bool {
        AppLanguage.allCases.contains { language in AppLanguage.$forced.withValue(language) { Session.settingsChangedLine } == line }
    }

    private func limitFarewell(of feed: EventFeed) {
        feed.limit?.cancel()
        feed.limit = scheduler.schedule(after: Self.farewellLimit) { [weak self] in self?.end(feed, gaveUp: true) }
    }

    /// The oldest feed is over; the next session's turn. `gaveUp`: it did not finish in time, so a turn was
    /// still ending (at rest a session finishes at once) and its line may not have been seen.
    private func end(_ feed: EventFeed, gaveUp: Bool) {
        guard !feed.isOver else { return }
        feed.close()
        feeds.removeAll { $0 === feed }
        guard let next = feeds.first else { return }
        if feed.saidWhy || gaveUp {
            // A turn was cut: a notice replaces what the bar shows, so it must not cost the owner the line.
            if next.notice == .backgroundInterrupted {
                next.notice = .turnAndBackgroundInterrupted
            } else {
                next.notice = feed.saidWhy ? nil : .turnInterrupted
            }
        }
        deliver(next)
    }

    private func startIfAllowed() {
        guard let session, permissions.status().accessibility.isGranted else { return }
        do {
            try session.start(preparingVoice: voice.isReady)
            startFailure = nil
            setListening(true)
        } catch {
            startFailure = error
            setListening(false)
        }
    }

    /// The model is loaded: restart the input monitor with `preparingVoice: true` (Kit sees it prepared and
    /// reports `.voice(.ready)` without loading anything).
    private func voiceBecameReady() {
        guard isListening, let session else { return }
        do {
            try session.start(preparingVoice: true)
        } catch {
            startFailure = error
            setListening(false)
        }
    }

    private func setListening(_ listening: Bool) {
        guard listening != isListening else { return }
        isListening = listening
        onStatusChange?()
    }
}
