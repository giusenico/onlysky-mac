// OnlySkyAppCore — what the panel under OnlySky's icon says and offers, from a snapshot of the app (`MenuSnapshot`). No drawing here
// (`UI/MenuPanelView`) and no window (`StatusItemController` in the app).
//
//   1. the sky: what OnlySky is doing, or what it needs, and the one control that goes with it: «Ferma» while anything runs, else the button
//      that sees to what is missing, else the switch of the continuous listening;
//   2. the field to type in, and the two modes;
//   3. what is going on: the background tasks and the alerts, each with its own way out; the last reply;
//   4. «Lavagna», «Cosa dire», «Ascolta solo me»; the month's spend, the settings and «Altro».
//
// Stopping comes before everything: whatever else is wrong, what runs can be stopped from here.
import Foundation
import OnlySkyContract
import OnlySkyKit

/// What the panel shows, gathered by the app.
public struct MenuSnapshot: Equatable, Sendable {
    public var state: SessionState = .idle
    public var mode = ModeDisplay(running: nil, desired: .dryRun)
    /// The talk key's event tap runs (Accessibility granted).
    public var listening = false
    public var voice: VoicePreparationModel.Phase = .notPrepared
    public var startError: String?
    public var keyPresent = true
    public var talkKey: TalkKeyChoice = .default
    public var typeShortcut = TypeShortcut.off
    public var spend: SpendPresentation?
    /// The switch (on, or on its way).
    public var continuousListening = false
    /// Really listening: the bars in the icon and «Ti ascolto».
    public var continuousListeningActive = false
    /// «Ascolta solo me»: Kit's state (on or off, and whether it shows).
    public var ownerVoice = OwnerVoiceState()
    /// The whole last reply (in memory only).
    public var lastReply: String?
    /// The live board is open.
    public var boardOpen = false
    public var tasks: [BackgroundTaskSummary] = []
    /// The standing alerts, oldest first.
    public var alerts: [AlertSummary] = []

    public init() {}
}

/// Something that only the owner can see to, the most pressing one.
public enum MenuNeed: Equatable, Sendable {
    case startError(String), talkKey, apiKey, voiceDownload, voiceFailed

    public init?(_ snapshot: MenuSnapshot) {
        if let error = snapshot.startError {
            self = .startError(error)
        } else if !snapshot.listening {
            self = .talkKey
        } else if !snapshot.keyPresent {
            self = .apiKey
        } else {
            switch snapshot.voice {
            case .ready, .preparing: return nil
            case .notPrepared: self = .voiceDownload
            case .failed: self = .voiceFailed
            }
        }
    }

    var title: String {
        switch self {
        case .startError: tr("C'è un problema", "There’s a problem")
        case .talkKey: tr("Manca un permesso", "Permission needed")
        case .apiKey: tr("Manca la chiave", "No API key")
        case .voiceDownload: tr("Manca la voce", "Voice missing")
        case .voiceFailed: tr("Voce ferma", "Voice not working")
        }
    }

    var detail: String {
        switch self {
        case .startError(let error): DisplayText.clean(error, maxLength: 90)
        case .talkKey: tr("Accessibilità, per il tasto per parlare", "Accessibility, for the talk key")
        case .apiKey: tr("Solo comandi semplici", "Only simple commands")
        case .voiceDownload: tr("Si scarica una volta sola", "A one-time download")
        case .voiceFailed: tr("Per ora puoi scrivermi", "You can type to me for now")
        }
    }

    var button: String {
        switch self {
        case .startError, .voiceFailed: tr("Controlla", "Check")
        case .talkKey: tr("Concedi", "Allow")
        case .apiKey: tr("Aggiungi", "Add")
        case .voiceDownload: tr("Scarica", "Download")
        }
    }

    /// Where it is seen to.
    var action: StatusMenuAction { self == .apiKey ? .apiKey : .onboarding }
}

/// A press in the panel. Each goes through one gate (`StatusItemController.perform`) with the strictness of its `action`.
public enum MenuPanelCommand: Equatable, Sendable {
    case stop, continuousListening, onlyOwner, board, help, lastReply, settings, permissions, journal, quit
    case need(MenuNeed), mode(ExecutionMode), stopTask(UUID), removeAlert(Int), removeAllAlerts

    public var action: StatusMenuAction {
        switch self {
        case .stop: .stop
        case .continuousListening: .continuousListening
        case .onlyOwner: .onlyOwner
        case .board: .board
        case .help: .help
        case .lastReply: .lastReply
        case .settings: .settings
        case .permissions: .onboarding
        case .journal: .journal
        case .quit: .quit
        case .need(let need): need.action
        case .mode(let mode): mode == .act ? .chooseAct : .chooseDryRun
        case .stopTask: .stopTask
        case .removeAlert, .removeAllAlerts: .removeAlert
        }
    }

    /// What opens something else leaves the panel; what changes something in it stays to show it.
    public var closesPanel: Bool {
        switch self {
        case .board, .help, .lastReply, .settings, .permissions, .journal, .quit, .need: true
        case .stop, .continuousListening, .onlyOwner, .mode, .stopTask, .removeAlert, .removeAllAlerts: false
        }
    }
}

/// The top of the panel.
struct MenuHead: Equatable {
    enum Glyph: Equatable { case cloud, wave, dots, kite, exclamation }
    enum Control: Equatable { case listening(isOn: Bool), stop, need(MenuNeed) }

    let title: String
    let detail: String
    let hour: SkyHour
    let glyph: Glyph
    let control: Control

    init(_ snapshot: MenuSnapshot) {
        let need = MenuNeed(snapshot)
        let alsoListens = snapshot.continuousListeningActive ? tr("Ti ascolto anche adesso", "I’m still listening") : tr("Esc Esc ferma tutto", "Esc Esc stops everything")
        switch snapshot.state {
        case .listening:
            (title, detail, hour, glyph, control) = (Self.listening, alsoListens, .morning, .wave, .stop)
        case .thinking:
            (title, detail, hour, glyph, control) = (tr("Ci penso", "Thinking"), alsoListens, .blueHour, .dots, .stop)
        case .acting:
            (title, detail, hour, glyph, control) = (Self.working, alsoListens, .noon, .kite, .stop)
        case .background:
            (title, detail, hour, glyph, control) = (Self.working, alsoListens, .blueHour, .dots, .stop)
        case .awaitingConfirmation:
            (title, detail, hour, glyph, control) = (tr("Aspetto te", "Your turn"), tr("C'è una conferma da dare", "Something needs your OK"), .sunset, .exclamation, .stop)
        case .idle:
            if let need {
                (title, detail, hour, glyph, control) = (need.title, need.detail, .sunset, .exclamation, .need(need))
            } else if snapshot.continuousListeningActive {
                (title, detail, hour, glyph, control) = (Self.listening, tr("Parla quando vuoi", "Talk whenever you like"), .morning, .wave, .listening(isOn: true))
            } else if snapshot.continuousListening {
                (title, detail, hour, glyph, control) = (tr("Un attimo", "One moment"), snapshot.voice == .preparing ? MenuPanelTexts.voicePreparing : tr("Accendo l'ascolto", "Starting to listen"), .day, .cloud, .listening(isOn: true))
            } else {
                let key = snapshot.talkKey.shortName
                let detail = snapshot.voice == .ready ? tr("Tieni premuto \(key) e parla", "Hold \(key) and talk") : MenuPanelTexts.voicePreparing
                (title, self.detail, hour, glyph, control) = (tr("Pronto", "Ready"), detail, .day, .cloud, .listening(isOn: false))
            }
        }
    }

    private static var listening: String { tr("Ti ascolto", "Listening") }
    private static var working: String { tr("Al lavoro", "Working") }
}

/// One line of «In corso».
struct MenuRow: Identifiable, Equatable {
    enum Kind: Hashable { case task(UUID), alert(Int) }

    let id: Kind
    let text: String
    let detail: String?

    /// What its button does, for VoiceOver and the tooltip.
    var removal: String {
        switch id {
        case .task: tr("Ferma questo compito", "Stop this task")
        case .alert: tr("Togli questo avviso", "Remove this alert")
        }
    }

    static func all(_ snapshot: MenuSnapshot, now: Date) -> [MenuRow] {
        snapshot.tasks.map { MenuRow(id: .task($0.id), text: clean($0.text), detail: since($0.startedAt, now: now)) }
            + snapshot.alerts.map { MenuRow(id: .alert($0.id), text: StatusMenuLabels.alert($0), detail: $0.date.flatMap { until($0, now: now) }) }
    }

    private static func clean(_ text: String) -> String { DisplayText.clean(text, maxLength: StatusMenuLabels.maxAlertLength) }

    static func since(_ start: Date, now: Date) -> String {
        let minutes = Int(max(0, now.timeIntervalSince(start)) / 60)
        switch minutes {
        case 0: return tr("appena iniziato", "just started")
        case 1: return tr("da un minuto", "for a minute")
        case ..<60: return tr("da \(minutes) minuti", "for \(minutes) minutes")
        default: return tr("da più di un'ora", "for over an hour")
        }
    }

    /// Nil from a day on, where the alert's own words say it better. Rounded up: with a second to go it is not yet over.
    static func until(_ date: Date, now: Date) -> String? {
        let seconds = date.timeIntervalSince(now), minutes = Int((max(0, seconds) / 60).rounded(.up))
        switch minutes {
        case 0: return tr("adesso", "now")
        case 1: return tr("fra meno di un minuto", "in less than a minute")
        case ..<60: return tr("fra \(minutes) minuti", "in \(minutes) minutes")
        case ..<(24 * 60):
            let (hours, rest) = (minutes / 60, minutes % 60)
            let inHours = hours == 1 ? tr("fra un'ora", "in an hour") : tr("fra \(hours) ore", "in \(hours) hours")
            return rest == 0 ? inHours : tr("\(inHours) e \(rest) min", "\(inHours) and \(rest) min")
        default: return nil
        }
    }
}

enum MenuPanelTexts {
    static var typeHere: String { tr("Scrivi una richiesta", "Type a request") }
    static var stop: String { tr("Ferma", "Stop") }
    static var voicePreparing: String { tr("Voce in preparazione…", "Getting voice ready…") }
    static var going: String { tr("In corso", "In progress") }
    static var readWhole: String { tr("Clicca per leggerla tutta", "Click to read all of it") }
    static var removeAlerts: String { tr("Togli gli avvisi", "Remove alerts") }
    static var help: String { tr("Cosa dire", "What to say") }
    static var onlyMe: String { tr("Ascolta solo me", "Only my voice") }

    /// Under the two modes: what the running one does, or that the other is on its way.
    static func caption(_ mode: ModeDisplay) -> String {
        if let pending = mode.pending.flatMap(mode.pendingTitle) { return pending }
        return mode.selected == .act
            ? tr("Muove il puntatore, clicca e scrive per te", "Moves the pointer, clicks and types for you")
            : tr("Ti indica dove cliccare, non tocca nulla", "Shows you where to click, touches nothing")
    }
}

/// A click on the icon while the panel is up takes it away: by the time the icon hears of it, that same click may already have closed it as any
/// click elsewhere does, and it must not come back.
public enum MenuPanelToggle {
    /// What closed it and the icon's press are the same click within this. Their own times cannot be compared: the press is an event made anew.
    static let sameClickSeconds: TimeInterval = 0.4

    /// `closedElsewhereAt`: when a click elsewhere, or what took the keyboard, last closed it (`systemUptime`).
    public static func opens(isOpen: Bool, closedElsewhereAt: TimeInterval?, now: TimeInterval) -> Bool {
        !isOpen && closedElsewhereAt.map { now - $0 > sameClickSeconds } ?? true
    }

    /// A request starts, said with the panel up: OnlySky's hands stay still under it, so it gets out of the way. Not while something is being
    /// written in it, and not for a task that was running when the owner opened it to look.
    public static func leaves(from: SessionState, to: SessionState, isWriting: Bool) -> Bool {
        !isWriting && [.idle, .listening, .background].contains(from) && [.thinking, .acting].contains(to)
    }
}

/// Where the panel goes: under its icon, on the icon's screen.
public enum MenuPanelGeometry {
    public static let width: CGFloat = 348
    static let gap: CGFloat = 6
    static let margin: CGFloat = 8

    /// AppKit's coordinates. `icon`: the icon in the menu bar; `screen`: the visible frame of its screen.
    public static func frame(size: CGSize, under icon: CGRect, in screen: CGRect) -> CGRect {
        let top = min(icon.minY, screen.maxY) - gap, height = min(size.height, max(0, top - screen.minY - margin))
        let x = min(max(icon.midX - size.width / 2, screen.minX + margin), max(screen.minX + margin, screen.maxX - margin - size.width))
        return CGRect(x: x, y: top - height, width: size.width, height: height)
    }
}

/// Where each control of the panel is and what it does, as far as it changes by itself: a task ends, an alert goes off, somebody says «ascolta tutti».
private struct MenuArrangement: Equatable {
    let control: MenuHead.Control
    let rows: [MenuRow.Kind]
    let isTimed: [Bool]
    let hasReply: Bool
    let onlyOwner: Bool?
    let hasSpendDetail: Bool

    init(_ snapshot: MenuSnapshot, _ rows: [MenuRow]) {
        control = MenuHead(snapshot).control
        self.rows = rows.map(\.id)
        isTimed = rows.map { $0.detail != nil }
        hasReply = snapshot.lastReply != nil
        onlyOwner = OwnerVoiceTexts.showsInMenu(snapshot.ownerVoice) ? snapshot.ownerVoice.onlyOwner : nil
        hasSpendDetail = snapshot.spend?.detail != nil
    }
}

/// What the panel shows now. The app gives it a snapshot whenever something changes, and a tick while it is open.
@MainActor
public final class MenuPanelModel: ObservableObject {
    @Published public private(set) var snapshot = MenuSnapshot()
    @Published private(set) var rows: [MenuRow] = []
    /// The rows of «Altro» are out.
    @Published var showsMore = false
    @Published public private(set) var isOpen = false
    /// Its words are asked for again (a view keeps those it was drawn with).
    @Published private(set) var language = AppLanguage.current
    public var perform: ((MenuPanelCommand) -> Void)?
    /// When something last took another thing's place.
    private var movedAt: Date?
    /// Nobody presses on purpose what has been there for less.
    private static let settleSeconds: TimeInterval = 0.5

    public init() {}

    public func update(_ next: MenuSnapshot, now: Date = Date()) {
        let before = MenuArrangement(snapshot, rows)
        if next != snapshot { snapshot = next }
        let nextRows = MenuRow.all(snapshot, now: now)
        if nextRows != rows { rows = nextRows }
        if isOpen, MenuArrangement(snapshot, rows) != before { movedAt = now }
    }

    /// The minutes go by.
    public func tick(now: Date = Date()) { update(snapshot, now: now) }

    /// False: the second press of a double click, or one on what has only just come under the pointer. «Ferma» gone, the switch that opens the
    /// microphone is in its place; one alert removed, the next is under the same ✕. Stopping is never refused.
    public func isMeant(_ command: MenuPanelCommand, clickCount: Int, now: Date = Date()) -> Bool {
        guard command != .stop else { return true }
        return clickCount < 2 && movedAt.map { !(0..<Self.settleSeconds).contains(now.timeIntervalSince($0)) } ?? true
    }

    public func opened() {
        showsMore = false
        movedAt = nil
        isOpen = true
    }

    public func closed() { isOpen = false }

    public func languageChanged(now: Date = Date()) {
        language = .current
        tick(now: now)
    }
}
