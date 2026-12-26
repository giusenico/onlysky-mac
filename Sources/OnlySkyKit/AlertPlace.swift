// OnlySkyKit — where an order for later is carried out: «fra un'ora premi invio», «ogni volta che batto le mani incolla». By then another app, page or
// document may be in front, and a key goes to whatever is. What the Mac does by itself, with no planner, is for where it was asked: the same app,
// and for whatever writes, deletes, sends or closes the same page or window too. Elsewhere nothing of it is done, and that is said. A scroll, a
// page turn, the sound and an app to open are for anywhere.
//
// A sound may come from a video: what cannot be taken back waits for a click each time.
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels

struct AlertPlace: Sendable {
    let bundleID: String
    /// Of a browser's page.
    private let host: String?
    /// Nil in a terminal, where it tells what is running («swift-build», then «-zsh»): the app is all that is known of the place, and the gate asks
    /// for a click for each key and text there.
    private let title: String?

    init(_ table: UISnapshot, gate: SafetyGate) {
        bundleID = table.bundleID
        host = gate.isBrowser(table.bundleID) ? table.pageHost?.lowercased() : nil
        let isTerminal = SafetyPolicy.isTerminalApp(bundleID: table.bundleID, appName: table.appName)
        let holdsMessages = gate.policy.isMessaging(bundleID: table.bundleID) || SafetyPolicy.matches(table.bundleID, anyOf: gate.policy.mailBundleIDs)
        title = isTerminal ? nil : Self.withoutCounts(DictationField.document(in: table.windowTitle ?? ""), holdsMessages: holdsMessages)
    }

    /// «In entrata – 23 messaggi, 2 non letti», «Marta - 1 new item - Slack»: how many there are is not the window's name. «(3)» may be of a file's.
    private static func withoutCounts(_ title: String, holdsMessages: Bool) -> String {
        let named = holdsMessages ? title.replacingOccurrences(of: #"\s*[(\[]\d+\+?[)\]]"#, with: "", options: .regularExpression) : title
        let parts = named.replacingOccurrences(of: #"\s+[—–|·-]\s+|,\s+"#, with: "\n", options: .regularExpression).split(separator: "\n").map(String.init)
        let kept = parts.filter { $0.range(of: count, options: [.regularExpression, .caseInsensitive]) == nil }
        return (kept.isEmpty ? parts : kept).joined(separator: "\n")
    }
    private static let count = #"^\d[\d.,]*\+?(?:\s+(?:messagg[io]|non|lett[aeio]|da leggere|nuov[aeio]|element[io]|notific(?:a|he)|e-?mail|chat|new|unread|messages?|items?|notifications?|chats?))+$"#

    func isSame(as now: AlertPlace, for reach: AlertReach) -> Bool {
        guard bundleID == now.bundleID else { return false }
        guard reach == .page else { return true }
        return host != nil || now.host != nil ? host == now.host : title == now.title
    }
}

/// How much of where it was asked an action needs to find there.
enum AlertReach: Int, Comparable {
    case anywhere, app, page

    static func < (one: AlertReach, other: AlertReach) -> Bool { one.rawValue < other.rawValue }

    init(of actions: [Action]) { self = actions.map { AlertReach($0) }.max() ?? .anywhere }

    init(_ action: Action) {
        self = switch action {
        case _ where SoundKey(action) != nil: .anywhere
        case .scroll, .open, .wait, .say, .ask, .done, .escalate: .anywhere
        case .key(let chord) where chord.modifiers.isEmpty && ["pagedown", "pageup"].contains(chord.key): .anywhere
        case .key(let chord) where Self.changesNothing(chord): .app
        default: .page
        }
    }

    /// Moves, looks, copies, or opens one more.
    private static func changesNothing(_ chord: KeyChord) -> Bool {
        let key = chord.key.lowercased()
        if ["up", "down", "left", "right", "home", "end", "pageup", "pagedown", "escape"].contains(key) { return true }
        if key == "tab" { return chord.modifiers.contains(.ctrl) }
        return chord.modifiers.contains(.cmd) && ["t", "n", "r", "f", "a", "c", "s", "p", "l", "=", "+", "-", "0", "[", "]"].contains(key)
    }
}

/// What an alert has the Mac do by itself.
struct AlertOrder {
    let alert: StandingAlert
    /// Of the whole of it: «cancella tutto» selects nothing where it may not delete.
    let reach: AlertReach
}

extension Session {
    /// The steps that `words` stand for when their time comes; nil when a planner reads them.
    func stepsLater(_ words: String, preferences: [String] = []) -> [Action]? {
        guard let order = AlertPhrases.order(in: words),
              case .instant(let actions) = route(for: order, snapshot: nil, preferences: preferences, continues: false, takesUp: false, now: timing.now()) else { return nil }
        return actions
    }

    func needsPlace(_ words: String, _ purpose: AlertPurpose) -> Bool {
        purpose == .act && stepsLater(words).map { AlertReach(of: $0) > .anywhere } == true
    }

    /// Where the owner is now. Nil: OnlySky's own window or an app it never looks at is in front, or the screen cannot be read.
    func placeNow() async -> AlertPlace? {
        let unknown = neverLookedAt.union([CaptureGuard.ownBundleID])
        if let front = await deps.frontWindow?.frontWindow(), CaptureGuard.isExcluded(front.bundleID, by: unknown) { return nil }
        guard let table = try? await deps.ui.snapshot(maxElements: timing.maxElements), !table.bundleID.isEmpty, !CaptureGuard.isExcluded(table.bundleID, by: unknown) else { return nil }
        return AlertPlace(table, gate: deps.gate)
    }
}

extension TurnRun {
    static let soundAlertCode = "sound_alert"

    /// The screen is not the one it was asked on. After an app that the order itself opens, it is that app.
    func isElsewhere(_ action: Action) -> Bool {
        guard let alertOrder, snapshotIsLive, opensForMoreIn == nil, AlertReach(action) > .anywhere else { return false }
        return alertOrder.alert.place?.isSame(as: AlertPlace(snapshot, gate: deps.gate), for: alertOrder.reach) != true
    }

    /// Said now, and written until the owner is back.
    func stopElsewhere(_ action: Action, _ order: AlertOrder) -> StepResult {
        let line = Messages.alertElsewhere(order.alert.words)
        recordSkipped(action, .elsewhere, line)
        session.write(line)
        session.say(line)
        return stop(line, emitting: false)
    }

    func waitsForClickAtSound(_ action: Action) -> Bool {
        guard case .sound? = alertOrder?.alert.check else { return false }
        return Self.cannotBeTakenBack(action)
    }

    static func cannotBeTakenBack(_ action: Action) -> Bool {
        if WindowButton(action) == .close { return true }
        switch action {
        case .type: return true
        case .key(let chord):
            let key = chord.key.lowercased()
            // Space presses the button that has the focus.
            return ["return", "enter", "delete", "forwarddelete", "space"].contains(key) || chord.modifiers.contains(.cmd) && ["v", "x", "w", "q", "z"].contains(key)
                || key.count == 1 && chord.modifiers.isDisjoint(with: [.cmd, .ctrl])
        default: return false
        }
    }
}
