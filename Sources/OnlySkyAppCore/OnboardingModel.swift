// OnlySkyAppCore — onboarding: the three permissions with live status. Polling uses check-only calls; a
// system prompt or a System Settings pane appears only from `perform(_:for:)`, i.e. a click on a row's button.
import Combine
import Foundation
import OnlySkyContract
import OnlySkyPlatform

/// Check-only permission status (Platform's `Permissions.status()` in the app).
@MainActor
public protocol PermissionChecking: AnyObject {
    func status() -> PermissionStatus
}

/// The only calls that may show a system prompt or open System Settings.
@MainActor
public protocol PermissionRequesting: AnyObject {
    func request(_ kind: PermissionKind)
    func openSettings(_ kind: PermissionKind)
}

public enum PermissionAction: Equatable, Sendable {
    /// Platform's explicit request (may show the system prompt).
    case request
    /// The right Privacy pane of System Settings (`x-apple.systempreferences:` URL).
    case openSettings

    public var title: String {
        switch self {
        case .request: return tr("Chiedi il permesso", "Ask for Permission")
        case .openSettings: return tr("Apri Impostazioni di Sistema", "Open System Settings")
        }
    }
}

public struct PermissionRow: Equatable, Identifiable, Sendable {
    public let kind: PermissionKind
    public let state: PermissionState

    public init(kind: PermissionKind, state: PermissionState) {
        self.kind = kind
        self.state = state
    }

    public var id: String { kind.rawValue }
    public var isGranted: Bool { state.isGranted }

    public var title: String {
        switch kind {
        case .accessibility: return tr("Accessibilità", "Accessibility")
        case .screenRecording: return tr("Registrazione schermo", "Screen & System Audio Recording")
        case .microphone: return tr("Microfono", "Microphone")
        case .inputMonitoring: return tr("Monitoraggio input", "Input Monitoring")
        }
    }

    public var purpose: String {
        switch kind {
        case .accessibility: return tr(
            "Per leggere i pulsanti dell'app in primo piano, muovere il puntatore, cliccare, scrivere e sentire il tasto per parlare.",
            "Lets OnlySky read the buttons of the app you’re using, move the pointer, click, type, and notice when you hold down the talk key."
        )
        case .screenRecording: return tr(
            "Per guardare lo schermo quando una richiesta lo richiede (l'immagine va a Claude) e capire quando si è fermato dopo un'azione.",
            "Lets OnlySky look at your screen when a request needs it (the picture is sent to Claude, Anthropic’s AI) and see when the screen has settled after an action. It never records your Mac’s audio."
        )
        case .microphone: return tr(
            "Per ascoltarti mentre tieni premuto il tasto per parlare, o sempre se attivi l'ascolto continuo.",
            "Lets OnlySky hear you while you hold down the talk key (the right Option key, unless you change it), or all the time if you turn on continuous listening. Your voice is turned into text on this Mac."
        )
        case .inputMonitoring: return tr("Per sentire il tasto per parlare.", "Lets OnlySky notice when you hold down the talk key.")
        }
    }

    public var statusText: String {
        switch state {
        case .granted: return tr("concesso", "allowed")
        case .notGranted: return tr("non concesso", "not allowed")
        case .notDetermined: return tr("da chiedere", "not asked yet")
        case .denied: return tr("negato", "denied")
        case .restricted: return tr("bloccato dal sistema", "blocked by the system")
        }
    }

    /// The buttons the row offers (none once granted). A microphone never asked can be requested; once
    /// denied only System Settings can change it. Accessibility and Screen Recording offer both.
    public var actions: [PermissionAction] {
        if isGranted { return [] }
        switch kind {
        case .microphone:
            return state == .notDetermined ? [.request] : [.openSettings]
        case .accessibility, .screenRecording, .inputMonitoring:
            return [.request, .openSettings]
        }
    }
}

@MainActor
public final class OnboardingModel: ObservableObject {
    public static let pollInterval: TimeInterval = 1
    public static let kinds: [PermissionKind] = [.accessibility, .screenRecording, .microphone]

    @Published public private(set) var rows: [PermissionRow] = []
    public private(set) var status: PermissionStatus?
    public private(set) var isPolling = false

    /// Called when a refresh finds a different status than the previous one.
    public var onStatusChange: ((PermissionStatus) -> Void)?

    private let checker: PermissionChecking
    private let requester: PermissionRequesting
    private let scheduler: Scheduling
    private var pollWork: ScheduledWork?

    public init(checker: PermissionChecking, requester: PermissionRequesting, scheduler: Scheduling) {
        self.checker = checker
        self.requester = requester
        self.scheduler = scheduler
    }

    public var allGranted: Bool { status?.allRequiredGranted ?? false }

    /// First launch, or any of the three permissions missing.
    public static func shouldShowAtLaunch(firstLaunch: Bool, status: PermissionStatus) -> Bool {
        firstLaunch || !status.allRequiredGranted
    }

    /// Check-only read of the three permissions.
    public func refresh() {
        let current = checker.status()
        let changed = current != status
        status = current
        rows = Self.kinds.map { PermissionRow(kind: $0, state: Self.state(of: $0, in: current)) }
        if changed { onStatusChange?(current) }
    }

    /// While the onboarding window is visible: refresh now, then every second.
    public func startPolling() {
        guard !isPolling else { return }
        isPolling = true
        refresh()
        scheduleNextPoll()
    }

    public func stopPolling() {
        isPolling = false
        pollWork?.cancel()
        pollWork = nil
    }

    /// A click on a row's button: the only place a prompt or System Settings can appear.
    public func perform(_ action: PermissionAction, for kind: PermissionKind) {
        switch action {
        case .request: requester.request(kind)
        case .openSettings: requester.openSettings(kind)
        }
        refresh()
    }

    private func scheduleNextPoll() {
        pollWork = scheduler.schedule(after: Self.pollInterval) { [weak self] in
            guard let self, self.isPolling else { return }
            self.refresh()
            self.scheduleNextPoll()
        }
    }

    static func state(of kind: PermissionKind, in status: PermissionStatus) -> PermissionState {
        switch kind {
        case .accessibility: return status.accessibility
        case .screenRecording: return status.screenRecording
        case .microphone: return status.microphone
        case .inputMonitoring: return status.inputMonitoring
        }
    }
}
