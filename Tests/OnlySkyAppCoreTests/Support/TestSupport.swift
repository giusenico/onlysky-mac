// Fakes and helpers for the app's view-model tests. Nothing here touches the system: no Keychain, no
// permission API, no event posting, no model download.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import OnlySkyPlatform
@testable import OnlySkyAppCore

// MARK: - Clock

/// A scheduler driven by hand: `advance(by:)` moves the clock and fires what became due, in time order.
@MainActor
final class ManualScheduler: Scheduling {
    private struct Item {
        let id: Int
        let fireAt: Date
        let action: @MainActor () -> Void
    }

    private(set) var now = Date(timeIntervalSinceReferenceDate: 1_000_000)
    /// The same clock as "seconds since start-up", for event timestamps. Kept as an exact sum of the
    /// advances (from 0), so `shownAt + 0.7` really is 0.7 later (a Date near 1e6 would round it).
    private(set) var uptime: TimeInterval = 0
    private var items: [Item] = []
    private var nextID = 0

    var pendingCount: Int { items.count }

    @discardableResult
    func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> ScheduledWork {
        let id = nextID
        nextID += 1
        items.append(Item(id: id, fireAt: now.addingTimeInterval(max(0, delay)), action: action))
        return ScheduledWork { [weak self] in
            self?.items.removeAll { $0.id == id }
        }
    }

    func advance(by seconds: TimeInterval) {
        let target = now.addingTimeInterval(seconds)
        while let next = items.filter({ $0.fireAt <= target }).min(by: { ($0.fireAt, $0.id) < ($1.fireAt, $1.id) }) {
            items.removeAll { $0.id == next.id }
            now = next.fireAt
            next.action()
        }
        now = target
        uptime += seconds
    }
}

/// Polls `condition` on the main actor, letting other tasks run, for at most `timeout` seconds.
@MainActor
func eventually(timeout: TimeInterval = 2, _ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(1))
    }
    return condition()
}

// MARK: - Preferences

func freshStore() -> InMemoryPreferences { InMemoryPreferences() }

// MARK: - Secrets

/// In-memory secret store that counts every call. `read` must never be needed by the app's key UI.
final class FakeSecretStore: SecretStoring, SecretPresenceChecking, @unchecked Sendable {
    var values: [String: String] = [:]
    var readCount = 0
    var writes: [(name: String, value: String)] = []
    var deletes: [String] = []
    var containsCount = 0
    var writeError: Error?

    func read(_ name: String) throws -> String? {
        readCount += 1
        return values[name]
    }

    func write(_ name: String, value: String) throws {
        if let writeError { throw writeError }
        writes.append((name, value))
        values[name] = value
    }

    func delete(_ name: String) throws {
        deletes.append(name)
        values[name] = nil
    }

    func contains(_ name: String) -> Bool {
        containsCount += 1
        return values[name] != nil
    }
}

struct FakeKeychainError: Error, LocalizedError {
    var errorDescription: String? { "Portachiavi: scrittura non riuscita (OSStatus -25293)" }
}

// MARK: - Permissions

@MainActor
final class FakePermissions: PermissionChecking, PermissionRequesting {
    var current = PermissionStatus(accessibility: .notGranted, screenRecording: .notGranted, microphone: .notDetermined, inputMonitoring: .notGranted)
    var statusCalls = 0
    var requests: [PermissionKind] = []
    var opened: [PermissionKind] = []

    func status() -> PermissionStatus {
        statusCalls += 1
        return current
    }

    func request(_ kind: PermissionKind) {
        requests.append(kind)
    }

    func openSettings(_ kind: PermissionKind) {
        opened.append(kind)
    }

    func grantAll() {
        current = PermissionStatus(accessibility: .granted, screenRecording: .granted, microphone: .granted, inputMonitoring: .notGranted)
    }

    func set(accessibility: PermissionState) {
        current = PermissionStatus(
            accessibility: accessibility, screenRecording: current.screenRecording,
            microphone: current.microphone, inputMonitoring: current.inputMonitoring
        )
    }
}

// MARK: - Voice

struct FakeVoiceError: Error, LocalizedError {
    var errorDescription: String? { "rete assente" }
}

final class FakeVoiceEngine: VoicePreparing, @unchecked Sendable {
    private let lock = NSLock()
    private var prepared = false
    private var calls = 0
    var failure: Error?

    var isPrepared: Bool { lock.withLock { prepared } }
    var prepareCalls: Int { lock.withLock { calls } }

    func prepare() async throws {
        let failure = lock.withLock { () -> Error? in
            calls += 1
            return self.failure
        }
        try? await Task.sleep(for: .milliseconds(2))
        if let failure { throw failure }
        lock.withLock { prepared = true }
    }
}

// MARK: - Session

@MainActor
final class FakeSession: SessionDriving {
    let events: AsyncStream<SessionEvent>
    private let continuation: AsyncStream<SessionEvent>.Continuation
    let configuration: SessionConfiguration
    var starts: [Bool] = []
    var handled: [String] = []
    var cancels = 0
    var shutdowns = 0
    /// Kit's `Session.stopForSettingsChange()`.
    var settingsStops = 0
    /// What it still sends while the cut turn ends, before its events finish.
    var farewell: [SessionEvent] = []
    /// A turn that never ends: its events never finish either.
    var neverFinishes = false
    /// Runs when either stop is called.
    var onStop: (@MainActor () -> Void)?
    var startError: Error?
    var backgroundTaskCount = 0
    var backgroundTasks: [BackgroundTaskSummary] = []
    func stopBackgroundTask(_ id: UUID) { backgroundTasks.removeAll { $0.id == id } }
    /// The mode of the session its work was asked for (Kit's `Session.handOver(to:)`), and whether this one was given another's.
    private(set) var handedOverTo: ExecutionMode?
    private(set) var keptWork = false
    func handOver(to mode: ExecutionMode) -> KeptWork {
        handedOverTo = mode
        if mode == .act { backgroundTaskCount = 0 }
        return KeptWork()
    }
    func keep(_ work: KeptWork) { keptWork = true }
    /// Kit's `Session.monthlySpend`; every read is counted (Kit reads a file).
    var monthlySpend: MonthlySpend? {
        get {
            monthlySpendReads += 1
            return storedSpend
        }
        set { storedSpend = newValue }
    }
    private(set) var monthlySpendReads = 0
    private var storedSpend: MonthlySpend?
    /// Runs inside `handle(utterance:)`, like a turn (e.g. one that waits for an approval).
    var turn: (@MainActor () async -> Void)?

    init(configuration: SessionConfiguration) {
        self.configuration = configuration
        (events, continuation) = AsyncStream.makeStream(of: SessionEvent.self)
        voice.emit = { [continuation] in continuation.yield($0) }
    }

    /// Kit's «who is speaking» (`FakeOwnerVoice`).
    let voice = FakeOwnerVoice()
    var voiceState: OwnerVoiceState { voice.voiceState }
    func setOnlyOwner(_ on: Bool, restoring: Bool) -> Bool { voice.setOnlyOwner(on, restoring: restoring) }
    func downloadVoiceModel(progress: @escaping @Sendable (Double) -> Void) async throws { try await voice.downloadVoiceModel(progress: progress) }
    func forgetVoice() throws { try voice.forgetVoice() }
    func beginVoiceEnrolment() -> AsyncStream<VoiceEnrolmentEvent> { voice.beginVoiceEnrolment() }
    func endVoiceEnrolment() async { await voice.endVoiceEnrolment() }

    /// The board's calls, in order (`BoardDriving`).
    enum BoardCall: Equatable { case draw, stop, undo, close }
    private(set) var boardCalls: [BoardCall] = []
    func drawOnBoard() { boardCalls.append(.draw) }
    func stopDrawing() { boardCalls.append(.stop) }
    func undoOnBoard() { boardCalls.append(.undo) }
    func closeBoard() { boardCalls.append(.close) }
    var openBoard: BoardStatus?
    func keepBoard(_ board: BoardStatus) { openBoard = board }

    var alerts: [AlertSummary] = []
    func removeAlert(_ id: Int) { alerts.removeAll { $0.id == id } }
    func showHelp() {}
    func removeAllAlerts() { alerts = [] }

    func emit(_ event: SessionEvent) {
        continuation.yield(event)
    }

    func start(preparingVoice: Bool) throws {
        if let startError { throw startError }
        starts.append(preparingVoice)
        voice.log.append("start")
    }

    func handle(utterance: String) async {
        handled.append(utterance)
        await turn?()
    }

    func cancel() {
        cancels += 1
    }

    /// Like Kit's `stop()`: the events finish.
    func shutdown() {
        shutdowns += 1
        onStop?()
        if !neverFinishes { continuation.finish() }
    }

    func stopForSettingsChange() {
        settingsStops += 1
        onStop?()
        farewell.forEach(emit)
        if !neverFinishes { continuation.finish() }
    }

    /// Kit's `Session.setContinuousListening(_:)`: every call recorded (after it ends), optionally failing
    /// or held open until `finishContinuous()`.
    private(set) var continuousCalls: [Bool] = []
    var continuousError: Error?
    var holdContinuous = false
    private var heldContinuous: [CheckedContinuation<Void, Never>] = []
    var isHoldingContinuous: Bool { !heldContinuous.isEmpty }

    func setContinuousListening(_ on: Bool) async throws {
        if holdContinuous {
            await withCheckedContinuation { heldContinuous.append($0) }
        }
        if let continuousError { throw continuousError }
        continuousCalls.append(on)
    }

    /// Lets every held call finish, oldest first.
    func finishContinuous() {
        holdContinuous = false
        let held = heldContinuous
        heldContinuous = []
        held.forEach { $0.resume() }
    }
}

/// A `SessionCoordinator` over fake sessions, with in-memory settings and a manual clock.
@MainActor
final class CoordinatorHarness {
    private final class Box {
        var sessions: [FakeSession] = []
        var nextSpend: MonthlySpend?
    }

    let coordinator: SessionCoordinator
    let settings: SettingsModel
    let scheduler: ManualScheduler
    private let box = Box()

    /// Every session built so far, oldest first.
    var sessions: [FakeSession] { box.sessions }
    /// Kit's `monthlySpend` for the sessions built from now on.
    var nextSpend: MonthlySpend? {
        get { box.nextSpend }
        set { box.nextSpend = newValue }
    }

    init(
        scheduler: ManualScheduler? = nil, store: InMemoryPreferences = freshStore(),
        permissions: FakePermissions? = nil, approval: ApprovalModel? = nil
    ) {
        let scheduler = scheduler ?? ManualScheduler()
        let permissions = permissions ?? FakePermissions()
        self.scheduler = scheduler
        settings = SettingsModel(store: store)
        let voice = VoicePreparationModel(engine: FakeVoiceEngine(), store: store, isModelCached: { true })
        let box = box
        coordinator = SessionCoordinator(
            settings: settings, voice: voice, permissions: permissions, scheduler: scheduler, approval: approval
        ) { configuration in
            let session = FakeSession(configuration: configuration)
            session.monthlySpend = box.nextSpend
            box.sessions.append(session)
            return session
        }
    }
}

struct FakeStartError: Error, LocalizedError {
    var errorDescription: String? { "Impossibile ascoltare tastiera e mouse" }
}

// MARK: - Approval

@MainActor
final class FakePresenter: ApprovalPresenting {
    var log: [String] = []
    var presented: [ApprovalPrompt] = []

    func present(_ prompt: ApprovalPrompt) {
        log.append("present")
        presented.append(prompt)
    }

    func dismiss() {
        log.append("dismiss")
    }
}

extension ApprovalKeyEvent {
    /// A key-down as the keyboard produces it (HID system state, no process, no marker), unless overridden.
    static func key(
        _ keyCode: UInt16, command: Bool = false, shift: Bool = false, option: Bool = false, control: Bool = false,
        isRepeat: Bool = false, stateID: Int64? = 1, sourcePID: Int64? = 0, userData: Int64? = 0,
        timestamp: TimeInterval? = nil
    ) -> ApprovalKeyEvent {
        ApprovalKeyEvent(
            kind: .keyDown, keyCode: keyCode, command: command, shift: shift, option: option, control: control,
            isRepeat: isRepeat, sourceStateID: stateID, sourcePID: sourcePID, sourceUserData: userData,
            timestamp: timestamp
        )
    }

    /// A modifier change (⌘ pressed or released) from the keyboard, unless overridden.
    static func flags(command: Bool, stateID: Int64? = 1, sourcePID: Int64? = 0) -> ApprovalKeyEvent {
        ApprovalKeyEvent(
            kind: .flagsChanged, keyCode: 55, command: command, shift: false, option: false, control: false,
            isRepeat: false, sourceStateID: stateID, sourcePID: sourcePID, sourceUserData: 0, timestamp: nil
        )
    }

    /// The same event, pressed at `uptime` (seconds since start-up, like `NSEvent.timestamp`).
    func at(_ uptime: TimeInterval) -> ApprovalKeyEvent {
        var event = self
        event.timestamp = uptime
        return event
    }

    /// A click as the mouse or the trackpad produces it, unless overridden.
    static func click(stateID: Int64? = 1, sourcePID: Int64? = 0, userData: Int64? = 0) -> ApprovalKeyEvent {
        var event = key(0, stateID: stateID, sourcePID: sourcePID, userData: userData)
        event.kind = .other
        return event
    }

    static let commandReturn = key(36, command: true)
    static let plainReturn = key(36)
    static let escape = key(53)
}

extension ApprovalModel {
    /// A click on the panel's button, down and up at `uptime`. Returns true when it approved.
    @discardableResult
    func click(at uptime: TimeInterval?, _ event: ApprovalKeyEvent = .click()) -> Bool {
        var event = event
        event.timestamp = uptime
        buttonPressed(event)
        return buttonReleased(event, inside: true)
    }
}

enum Sample {
    static let request = ConfirmationRequest(
        action: .press(3), targetLabel: "Invia", appName: "Mail", reason: "l'etichetta contiene «invia»"
    )
    static let other = ConfirmationRequest(
        action: .key(KeyChord(modifiers: [.cmd], key: "q")), targetLabel: nil, appName: "Safari", reason: "chiude l'app"
    )
    static let frame = CGRect(x: 100, y: 200, width: 80, height: 24)
    static let record = TurnRecord(utterance: "scorri giù", route: "instant", actions: ["scroll down 3"], outcomes: ["dryRun"])
}

/// Walks stored properties (classes included) and collects every String found, to prove a secret is gone.
func allStrings(in value: Any, depth: Int = 6) -> [String] {
    if let string = value as? String { return [string] }
    guard depth > 0 else { return [] }
    return Mirror(reflecting: value).children.flatMap { allStrings(in: $0.value, depth: depth - 1) }
}
