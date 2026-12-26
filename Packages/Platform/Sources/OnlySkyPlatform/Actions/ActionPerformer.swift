import CoreGraphics
import Foundation
import OnlySkyContract
import os

enum PressResult: Equatable {
    case ok
    /// The element has no AXPress action (cells, static text, some custom views).
    case unsupported
    /// The app did not answer in time: the press may or may not have happened.
    case uncertain
    case failed(String)
}

/// An element the actor can act on, re-found from a snapshot id.
protocol ActionTarget: AnyObject {
    func observe() -> ObservedElement?
    func press() -> PressResult
    func focus() -> Bool
    func canSetValue() -> Bool
    func setValue(_ text: String) -> Bool
}

/// How an element found on screen (hit-test, keyboard focus) relates to the target.
enum TargetRelation: Equatable, Sendable {
    /// The target itself or one of its descendants.
    case target
    /// Anything else: another element, another window, another app.
    case other
    /// Could not be determined (Accessibility error or timeout).
    case unknown
}

/// The element that has keyboard focus, relative to the target.
struct FocusReport: Equatable, Sendable {
    var relation: TargetRelation
    var secure: Bool
}

/// Why typing must not happen right now, if at all.
enum SecureInputState: Equatable, Sendable {
    case none
    /// The focused element is a secure text field.
    case focusedSecureField
    /// Secure keyboard input is on system-wide (`IsSecureEventInputEnabled`).
    case secureEventInput
}

/// A `#N` element found again, with the area it was visible in when the snapshot was taken.
struct TargetLookup {
    let target: ActionTarget
    /// Window ∩ scroll areas at snapshot time, global points; nil if unknown.
    let clip: CGRect?
}

/// Two reasons of `SystemActor.lastRefusal` the caller may do something about.
public enum PointRefusal {
    /// The table names a row at the point, but something else is on top there: another control, or another app's window.
    public static let rowCovered = "point: not the row judged"
    /// What is on top at the point is not the frontmost app's.
    public static let otherApp = "point: other-app"
}

/// The system services `ActionPerformer` needs, faked in tests. The real one posts CGEvents and
/// uses Accessibility; coordinates are global screen points, origin top-left of the main display.
protocol ActorEnvironment: Sendable {
    /// Check-only: may this process post input events (Accessibility granted)?
    func canPostEvents() -> Bool
    /// Where the frontmost application is read from (live Accessibility, NSWorkspace).
    var frontmostReader: FrontmostReader { get }
    /// The pid recorded when `snapshot` was taken in this process; nil if the snapshot is unknown.
    func snapshotPID(for snapshot: UISnapshot) -> pid_t?
    /// Whether the elements behind `snapshot` are still held (evicted → every input action is stale).
    func snapshotRetention(_ snapshot: UISnapshot) -> SnapshotRetention
    /// Whether the table is of an app OnlySky never acts on: an excluded app or OnlySky itself.
    func refusesApp(of snapshot: UISnapshot) -> Bool
    func target(for element: UIElement, in snapshot: UISnapshot) -> TargetLookup?
    /// The topmost element at `point` (any app), relative to `target`.
    func topmostElement(at point: CGPoint, relativeTo target: ActionTarget) -> TargetRelation
    /// The focused element (any app), relative to `target`; nil if it cannot be read.
    func focusedElement(relativeTo target: ActionTarget) -> FocusReport?
    /// The topmost element at `point` (any app): its process and, when `row` is given, where it lies
    /// relative to that element. Nil when the hit-test fails (Accessibility error or timeout).
    func elementHit(at point: CGPoint, row: ActionTarget?) -> PointHit?
    /// The element under `point` by live hit-test, with the table's guards (`LiveElementReader`).
    func liveHit(at point: CGPoint) -> LiveHit
    /// What is under `point` in whatever app is on top there (`DropReader`), `front` left out.
    func dropHit(at point: CGPoint, besides front: pid_t?) -> DropHit
    func secureInputState() -> SecureInputState
    /// The cheap system-wide probe alone (`SecureInputProbe`): checked before every input action and
    /// between the steps of multi-step ones.
    func secureEventInputEnabled() -> Bool
    func displayBounds() -> [CGRect]
    func cursorLocation() -> CGPoint?
    func focusedWindowFrame() -> CGRect?
    /// The key (and the shift/option it needs) producing `character` in the current keyboard layout,
    /// translated with `holding` held (cmd selects the layout's Command layer).
    func layoutKey(for character: Character, holding: Set<Modifier>) async -> LayoutKey?
    /// One step of the real pointer (a mouse-moved event) to `point`; `previous`: where it was before,
    /// for the event's deltas (nil if unknown).
    func moveMouse(to point: CGPoint, from previous: CGPoint?) async -> Bool
    /// Left button down and up at `point`, with no pause in between.
    func clickMouse(at point: CGPoint) async -> Bool
    func typeText(_ text: String) async -> Bool
    func pressKey(_ code: CGKeyCode, modifiers: Set<Modifier>) async -> Bool
    /// Posts one key event: false if it could not be created or posted.
    func postKey(_ event: KeyEvent) async -> Bool
    /// One wheel notch in points; positive `deltaY` scrolls up, positive `deltaX` scrolls left.
    func scroll(deltaX: Int, deltaY: Int, at point: CGPoint?, modifiers: Set<Modifier>) async -> Bool
    /// False if cancelled.
    func sleep(milliseconds: Int) async -> Bool
    /// A monotonic clock, in seconds: what a glide is measured against.
    func uptime() -> TimeInterval
    /// Suspends until `uptime()` reaches `uptime`, as precisely as the system can; false if cancelled.
    func sleep(until uptime: TimeInterval) async -> Bool
    func applicationCandidates() -> [AppCandidate]
    func activate(_ app: AppCandidate) async -> Bool
    /// Posts one pointer event (`EventPoster.makeEvent`): false if it could not be created or posted.
    func postPointer(_ event: PointerEvent) async -> Bool
    /// The system double-click interval in seconds (`NSEvent.doubleClickInterval`).
    func doubleClickInterval() async -> TimeInterval
    /// Presses the close button of the frontmost app's window in use (`WindowButton`); nil: that window has none.
    func closeFocusedWindow() -> PressResult?
    /// The volume and the media keys (`SoundKey`).
    var sound: any SoundSystem { get }
}

/// `UIActing` logic: maps each `Action` to system primitives.
///
/// Safety rules, all checked before anything is posted, as close to the posting as possible:
/// - an input action against a snapshot whose elements were evicted from the registry answers
///   `.staleTarget` (an approved table that aged out must not hit whatever now sits at its frames);
/// - while secure keyboard input is on, the event tap is blind (no double Escape), so no input
///   action runs: refused before anything is posted or any AX action is invoked, re-checked with the
///   frontmost app and right before posting (at every step of the pointer's way to a target, after the
///   hover pause, before AXPress, before every scroll notch and every typed character — typing stops
///   mid-text and says how far it got);
/// - with a snapshot, every input action requires the snapshot's process to still be frontmost
///   (live Accessibility pid; bundle ID for snapshots this process did not take), otherwise
///   `.staleTarget`: re-checked after the layout lookup for keys, before every scroll notch, after
///   hovering for point clicks, and while typing (`typeKeystrokes`: once something was typed it is
///   `.failed`, saying how far it got);
/// - `#N` is read again (role, label, frame within 40 pt, still present), otherwise `.staleTarget`;
/// - the real pointer travels to the target in view (`glide(to:)`, up to 320 ms, calm 640) before every click,
///   gesture, hover and scroll, and before AXPress and `type #N`; so whatever was found or checked before it
///   left is found and checked again once it is there;
/// - `#N` must be the topmost thing at the centre of its visible part (hit-test), otherwise
///   `.staleTarget` — both before moving the pointer there and again before acting: right before AXPress,
///   and for clicks after a short hover pause, immediately followed by button down/up;
/// - `click x y` is hit-tested the same way (before moving, and after the hover pause right before
///   button down): the topmost element must belong to the snapshot's process and fit the row the
///   session judged the click against (`PointClickRule`), otherwise `.staleTarget`; with an
///   expectation (`perform(_:snapshot:expectedAtPoint:)`), the live element at the point must be the
///   one judged there instead (`PointExpectationRule`);
/// - keystrokes for `type #N` are sent only once keyboard focus is verified on the target and is not
///   a secure field; typing is refused while a secure field is focused or secure input is on (for
///   `type #N`, checked before focusing or clicking, so the refusal has no side effects).
struct ActionPerformer: Sendable {
    static let maxWaitMs = 5000
    static let maxScrollNotches = 50
    static let defaultScrollPointsPerNotch = 80
    /// A large app started for the first time takes several seconds.
    static let defaultOpenLimitMs = 10_000
    /// Focus checks after an AX focus request and after a click (every `focusPollIntervalMs`).
    static let focusChecksAfterFocus = 3
    static let focusChecksAfterClick = 10
    static let focusPollIntervalMs = 30
    /// Between moving the cursor onto the target and the final check before the click, so overlays
    /// that appear on hover (menus, popovers) are on screen when the check runs.
    static let hoverPauseMs = 50
    /// While typing, a live read of the app in front that took t is followed by the next after this many t at the soonest: a
    /// quick one comes before every character, a slow one makes a long text at most a quarter slower.
    static let frontReadSpacing = 4.0

    /// Reasons of a `.staleTarget`, besides those of a point (`PointExpectationRule.refusal`).
    static let evicted = "old table"
    static let otherApp = "other app in front"
    static let elementGone = "element gone or changed"
    static let elementCovered = "element covered or out of sight"
    static let rowGone = "point: row gone or changed"
    static let rowCovered = PointRefusal.rowCovered

    static var secureRefusal: ActionOutcome { .failed(tr("campo sicuro: digitazione rifiutata", "secure field: typing refused")) }
    /// Secure keyboard input is on: nothing is done (`SecureInputProbe.refusalMessage`).
    static var secureEventInputRefusal: ActionOutcome { .failed(SecureInputProbe.refusalMessage) }

    /// Secure keyboard input came on while typing: `sent` of `total` characters went out.
    static func secureInputInterrupted(sent: Int, of total: Int) -> ActionOutcome {
        .failed(tr("\(SecureInputProbe.refusalMessage) (digitazione interrotta dopo \(sent) di \(total) caratteri)",
            "\(SecureInputProbe.refusalMessage) (typing interrupted after \(sent) of \(total) characters)"))
    }

    /// Another app came to the front while typing: `sent` of `total` characters went out. Not `.staleTarget`, after which
    /// the caller would type the whole text again.
    static func otherAppInterrupted(sent: Int, of total: Int) -> ActionOutcome {
        .failed(tr("l'app in cui scrivevo non risulta più davanti (digitazione interrotta dopo \(sent) di \(total) caratteri)",
            "the app I was typing in no longer seems to be in front (typing interrupted after \(sent) of \(total) characters)"))
    }

    static var noPostingPermission: ActionOutcome {
        .failed(tr("permesso Accessibilità mancante: impossibile inviare eventi", "Accessibility permission missing: can’t send events"))
    }
    static var uncertainPress: ActionOutcome {
        .failed(
            tr("esito incerto: non ripetere (l'app non ha risposto ad AXPress, il comando potrebbe essere stato eseguito)",
                "uncertain outcome: do not repeat (the app did not answer AXPress, the command may have run)")
        )
    }

    let environment: ActorEnvironment
    let scrollPointsPerNotch: Int
    /// How the real pointer reaches a target (`glide(to:)`): asked again at each one.
    var pointerMotion: PointerMotion { motion() }
    private let motion: @Sendable () -> PointerMotion
    let openLimitMs: Int
    private let refusal = LastRefusal()

    /// Why the last action was answered `.staleTarget` (`SystemActor.lastRefusal`).
    var lastRefusal: String? { refusal.reason }

    var lastFailureDidNothing: Bool { refusal.didNothing }

    /// `.failed`, with nothing done (`SystemActor.lastFailureDidNothing`).
    func undone(_ message: String) -> ActionOutcome {
        refusal.didNothing = true
        return .failed(message)
    }

    /// `.staleTarget`, and why.
    func stale(_ reason: String) -> ActionOutcome {
        refusal.reason = reason
        return .staleTarget
    }

    init(
        environment: ActorEnvironment,
        scrollPointsPerNotch: Int = ActionPerformer.defaultScrollPointsPerNotch,
        pointerMotion: @escaping @autoclosure @Sendable () -> PointerMotion = .glide,
        openLimitMs: Int = ActionPerformer.defaultOpenLimitMs
    ) {
        self.environment = environment
        self.scrollPointsPerNotch = scrollPointsPerNotch
        motion = pointerMotion
        self.openLimitMs = openLimitMs
    }

    /// The element the live hit-test identifies at `point` (`LiveElementReader`); nil when there is
    /// nothing identifiable or nothing OnlySky may read there.
    func liveElement(at point: CGPoint) -> UIElement? {
        if case .element(let element) = environment.liveHit(at: point) { return element }
        return nil
    }

    /// Whose window a drag would end on at `point` (`SystemActor.dropPlace(at:)`).
    func dropPlace(at point: CGPoint) -> DropPlace {
        guard let front = environment.frontmostReader.forStaleCheck() else { return .inFront }
        return switch environment.dropHit(at: point, besides: front.pid) {
        case .inFront, .unavailable: .inFront
        case .refused: .refused
        case .spot(let spot): .otherApp(spot)
        }
    }

    /// As `perform(_:snapshot:expectedAtPoint:expectedAtDrop:)` with nothing identifiable judged at a
    /// drag's drop point.
    func perform(_ action: Action, snapshot: UISnapshot?, expectedAtPoint: UIElement?) async -> ActionOutcome {
        await perform(action, snapshot: snapshot, expectedAtPoint: expectedAtPoint, expectedAtDrop: nil)
    }

    /// As `perform(_:snapshot:)`, except the point actions, checked against what the gate judged by live
    /// hit-test (`liveElement(at:)`, nil = nothing identifiable) with `PointExpectationRule` instead of
    /// the row-vs-hit-test rule: `click x y` and `pointerClick` against `expectedAtPoint`; `drag` with
    /// the dragged item against `expectedAtPoint` and the drop target against `expectedAtDrop`.
    func perform(_ action: Action, snapshot: UISnapshot?, expectedAtPoint: UIElement?, expectedAtDrop: UIElement?) async -> ActionOutcome {
        await perform(action, snapshot: snapshot, expectedAtPoint: expectedAtPoint, end: .judged(expectedAtDrop))
    }

    /// The same, with what is expected where a drag or a stroke ends.
    func perform(_ action: Action, snapshot: UISnapshot?, expectedAtPoint: UIElement?, end: PointExpectation) async -> ActionOutcome {
        refusal.reset()
        switch action {
        case .clickPoint(let x, let y):
            if let refusal = secureEventInputBlock() { return refusal }
            if let snapshot, environment.snapshotRetention(snapshot) == .evicted { return stale(Self.evicted) }
            return await clickPoint(x: x, y: y, snapshot: snapshot, expected: expectedAtPoint)
        case .pointerClick(let x, let y, let button, let count, let modifiers):
            return await pointerClick(
                x: x, y: y, button: button, count: count, modifiers: modifiers, snapshot: snapshot, expectation: .judged(expectedAtPoint)
            )
        case .drag(let fromX, let fromY, let toX, let toY, let modifiers):
            return await drag(
                fromX: fromX, fromY: fromY, toX: toX, toY: toY, modifiers: modifiers, snapshot: snapshot,
                start: .judged(expectedAtPoint), end: end
            )
        case .stroke(let points, let holdMs, let smooth, let modifiers):
            return await stroke(points: points, holdMs: holdMs, smooth: smooth, modifiers: modifiers, snapshot: snapshot, start: .judged(expectedAtPoint), end: end)
        default:
            return await perform(action, snapshot: snapshot)
        }
    }

    /// The screen points `perform` will hit-test for `action`, computed without performing or
    /// hit-testing anything, so the host can clear its own overlays from them first: the point of
    /// `click x y`, `pointerClick` and `movePointer`; both ends of a `drag`; for `press`, `click #N` and
    /// `type #N`, the centre of the element's visible part (current frame ∩ the area recorded with the
    /// table) that a click would use. Empty when the action stops before any hit-test (a point off
    /// every display, a click count outside 1–3, no table or an element missing, changed or gone, an
    /// evicted table, an action with no hit-test) and when the table is of an app OnlySky never acts
    /// on (an excluded app, OnlySky itself), as `liveElement(at:)` refuses them. Conditions that can
    /// change before `perform` (secure input, the frontmost app) do not hide the points.
    func hitTestPoints(for action: Action, snapshot: UISnapshot?) -> [CGPoint] {
        guard Self.postsInput(action) else { return [] }
        if let snapshot, environment.snapshotRetention(snapshot) == .evicted || environment.refusesApp(of: snapshot) { return [] }
        let points: [CGPoint]
        switch action {
        case .clickPoint(let x, let y), .movePointer(let x, let y):
            points = [CGPoint(x: x, y: y)]
        case .pointerClick(let x, let y, _, let count, _):
            guard PointerGestures.clickCounts.contains(count) else { return [] }
            points = [CGPoint(x: x, y: y)]
        case .drag(let fromX, let fromY, let toX, let toY, _):
            points = [CGPoint(x: fromX, y: fromY), CGPoint(x: toX, y: toY)]
        case .stroke(let path, _, _, _):
            guard let first = path.first, let last = path.last else { return [] }
            points = (path.count == 1 ? [first] : [first, last]).map { CGPoint(x: $0.x, y: $0.y) }
        case .press(let id), .clickElement(let id), .type(let id?, _):
            guard let snapshot, let element = snapshot.element(id), let resolved = findAgain(element, in: snapshot),
                  let centre = visibleCentre(of: resolved) else { return [] }
            points = [centre]
        case .type(nil, _), .key, .holdKey, .scroll, .open, .wait, .say, .ask, .escalate, .done:
            return []
        }
        return points.allSatisfy(isOnDisplay) ? points : []
    }

    func perform(_ action: Action, snapshot: UISnapshot?) async -> ActionOutcome {
        refusal.reset()
        // For the Mac, not for the app in front: nothing of what follows is about it.
        if let sound = SoundKey(action) { return sound.perform(on: environment.sound) }
        if Self.postsInput(action), let refusal = secureEventInputBlock() { return refusal }
        if Self.postsInput(action), let snapshot, environment.snapshotRetention(snapshot) == .evicted { return stale(Self.evicted) }
        switch action {
        case .press(let id):
            return await press(id, in: snapshot)
        case .clickElement(let id):
            switch resolve(id, in: snapshot) {
            case .outcome(let outcome): return outcome
            case .target(let resolved): return await clickVisibleCentre(of: resolved, id: id, in: snapshot)
            }
        case .clickPoint(let x, let y):
            return await clickPoint(x: x, y: y, snapshot: snapshot)
        case .type(let id?, let text):
            return await type(text, into: id, in: snapshot)
        case .type(nil, let text):
            if let blocked = inputGate(snapshot) { return blocked }
            if let refusal = secureInputRefusal() { return refusal }
            guard !text.isEmpty else { return .ok }
            guard environment.canPostEvents() else { return Self.noPostingPermission }
            return await typeKeystrokes(text, snapshot: snapshot, failure: tr("digitazione non riuscita", "typing failed"))
        case .key where WindowButton(action) == .close:
            return closeWindow(snapshot)
        case .key(let chord):
            return await key(chord, snapshot: snapshot)
        case .holdKey(let chord, let ms):
            return await holdKey(chord, ms: ms, snapshot: snapshot)
        case .scroll(let direction, let amount, let modifiers):
            guard amount > 0 else { return undone(tr("quantità di scorrimento non valida: \(amount)", "invalid scroll amount: \(amount)")) }
            return await scroll(direction, amount: amount, modifiers: modifiers, snapshot: snapshot)
        case .open(let app):
            let name = app.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let candidate = AppResolver.resolve(name, among: environment.applicationCandidates()) else {
                return MissingApp.outcome(app)
            }
            return await open(candidate, called: app)
        case .wait(let ms):
            let clamped = min(max(ms, 0), Self.maxWaitMs)
            return await environment.sleep(milliseconds: clamped) ? .ok : .failed(tr("attesa interrotta", "wait interrupted"))
        case .say, .ask, .escalate, .done:
            // Turn-level verbs: handled by Kit, no effect here.
            return .ok
        case .pointerClick(let x, let y, let button, let count, let modifiers):
            return await pointerClick(x: x, y: y, button: button, count: count, modifiers: modifiers, snapshot: snapshot, expectation: .tableRow)
        case .drag(let fromX, let fromY, let toX, let toY, let modifiers):
            return await drag(fromX: fromX, fromY: fromY, toX: toX, toY: toY, modifiers: modifiers, snapshot: snapshot, start: .tableRow, end: .tableRow)
        case .stroke(let points, let holdMs, let smooth, let modifiers):
            return await stroke(points: points, holdMs: holdMs, smooth: smooth, modifiers: modifiers, snapshot: snapshot, start: .tableRow, end: .tableRow)
        case .movePointer(let x, let y):
            return await movePointer(x: x, y: y, snapshot: snapshot)
        }
    }

    /// `called`: as the action names it. An app that does not answer is not waited for longer than `openLimitMs`, nor after a stop.
    private func open(_ candidate: AppCandidate, called app: String) async -> ActionOutcome {
        let environment = environment
        if let opened = await TimeLimit.within(milliseconds: openLimitMs, { await environment.activate(candidate) }) {
            return opened ? .ok : .failed(tr("impossibile aprire: \(app)", "can’t open \(app)"))
        }
        guard !Task.isCancelled else { return .failed(tr("apertura interrotta: \(app)", "opening interrupted: \(app)")) }
        let isInFront = candidate.bundleID != nil && environment.frontmostReader.forStaleCheck()?.bundleID == candidate.bundleID
        return isInFront ? .ok : .failed(tr("\(app) non risponde", "\(app) isn’t responding"))
    }

    // MARK: - Frontmost app and secure input

    /// Actions that post input or invoke an AX action; `open`, `wait` and the turn verbs do not.
    static func postsInput(_ action: Action) -> Bool {
        switch action {
        case .press, .clickElement, .clickPoint, .pointerClick, .drag, .stroke, .movePointer, .type, .key, .holdKey, .scroll: return true
        case .open, .wait, .say, .ask, .escalate, .done: return false
        }
    }

    /// Secure keyboard input blinds the event tap: OnlySky never posts input it could not be stopped from posting.
    func secureEventInputBlock() -> ActionOutcome? {
        environment.secureEventInputEnabled() ? Self.secureEventInputRefusal : nil
    }

    /// Before input: secure keyboard input off, and the snapshot's process still frontmost. `other`: a process that may be in front
    /// instead, the one a drag ends on.
    func inputGate(_ snapshot: UISnapshot?, orInFront other: pid_t? = nil) -> ActionOutcome? {
        if let refusal = secureEventInputBlock() { return refusal }
        guard let reason = mismatchReason(snapshot) else { return nil }
        return other != nil && environment.frontmostReader.forStaleCheck()?.pid == other ? nil : stale(reason)
    }

    /// When the app the snapshot (and so the gate) was about is no longer in front.
    /// Nil when there is no snapshot to compare with, or the same process is still frontmost.
    private func mismatchReason(_ snapshot: UISnapshot?) -> String? {
        guard let snapshot else { return nil }
        // Live read only: a stale NSWorkspace value must never make a mismatch look like a match.
        guard let front = environment.frontmostReader.forStaleCheck() else { return "front app unknown" }
        if let pid = environment.snapshotPID(for: snapshot) {
            return front.pid == pid ? nil : Self.otherApp
        }
        return front.bundleID == snapshot.bundleID ? nil : Self.otherApp
    }

    private func secureInputRefusal() -> ActionOutcome? {
        switch environment.secureInputState() {
        case .none: return nil
        case .focusedSecureField: return Self.secureRefusal
        case .secureEventInput: return Self.secureEventInputRefusal
        }
    }

    // MARK: - Element targets

    private struct Resolved {
        let target: ActionTarget
        let observed: ObservedElement
        let clip: CGRect?
    }

    private enum Resolution {
        case target(Resolved)
        case outcome(ActionOutcome)
    }

    /// Finds `#id` again and revalidates it: another process in front, an element that cannot be
    /// found, or one that changed (stale rule) all give `.staleTarget`.
    private func resolve(_ id: Int, in snapshot: UISnapshot?) -> Resolution {
        guard let snapshot else { return .outcome(undone(tr("nessuna tabella elementi per #\(id)", "no element table for #\(id)"))) }
        guard let element = snapshot.element(id) else {
            return .outcome(undone(tr("elemento \(id) non trovato sullo schermo", "element \(id) not found on the screen")))
        }
        if let blocked = inputGate(snapshot) { return .outcome(blocked) }
        guard let resolved = findAgain(element, in: snapshot) else { return .outcome(stale(Self.elementGone)) }
        return .target(resolved)
    }

    /// The table's element found again unchanged (role, label, frame within 40 pt); nil otherwise.
    private func findAgain(_ element: UIElement, in snapshot: UISnapshot) -> Resolved? {
        guard let lookup = environment.target(for: element, in: snapshot),
              let observed = lookup.target.observe(),
              !StaleTargetRule.isStale(expected: element, observed: observed) else { return nil }
        return Resolved(target: lookup.target, observed: observed, clip: lookup.clip)
    }

    /// The centre of the element's visible part (current frame ∩ snapshot clip); nil if nothing is visible.
    private func visibleCentre(of resolved: Resolved) -> CGPoint? {
        let frame = resolved.observed.frame
        let visible = resolved.clip.map { frame.intersection($0) } ?? frame
        guard !visible.isNull, visible.width > 0, visible.height > 0 else { return nil }
        return CGPoint(x: visible.midX, y: visible.midY)
    }

    private enum VisiblePoint {
        case point(CGPoint)
        case outcome(ActionOutcome)
    }

    /// The centre of the element's visible part (current frame ∩ snapshot clip), verified to be on a
    /// display and to have the element itself on top.
    private func verifiedVisibleCentre(of resolved: Resolved, id: Int) -> VisiblePoint {
        guard let point = visibleCentre(of: resolved) else { return .outcome(stale(Self.elementCovered)) }
        guard isOnDisplay(point) else { return .outcome(undone(tr("elemento \(id) fuori dagli schermi", "element \(id) is off the screens"))) }
        switch environment.topmostElement(at: point, relativeTo: resolved.target) {
        case .target: return .point(point)
        case .other: return .outcome(stale(Self.elementCovered))
        case .unknown: return .outcome(undone(tr("impossibile verificare cosa c'è sopra #\(id): azione annullata",
            "can’t check what is on top of #\(id): action canceled")))
        }
    }

    private func press(_ id: Int, in snapshot: UISnapshot?) async -> ActionOutcome {
        var resolved: Resolved
        switch resolve(id, in: snapshot) {
        case .outcome(let outcome): return outcome
        case .target(let target): resolved = target
        }
        // AXPress acts on the element even when a sheet or another window covers it: require it on top.
        switch verifiedVisibleCentre(of: resolved, id: id) {
        case .outcome(let outcome): return outcome
        case .point(let point):
            switch await bringPointer(to: resolved, id: id, at: point, in: snapshot, interrupted: tr("pressione interrotta", "press interrupted")) {
            case .outcome(let outcome): return outcome
            case .target(let current): resolved = current
            }
        }
        if let refusal = secureEventInputBlock() { return refusal }
        switch resolved.target.press() {
        case .ok: return .ok
        case .unsupported: return await clickVisibleCentre(of: resolved, id: id, in: snapshot)
        case .uncertain: return Self.uncertainPress
        case .failed(let message): return .failed(message)
        }
    }

    /// Takes the pointer to `point`, the verified centre of `#id`, before an action that goes through
    /// Accessibility and does not need it there: the owner sees where OnlySky acts. On the way
    /// cancellation and secure input stop the action; then the element is found and hit-tested again, as
    /// before a click, and returned as it is now. Without posting permission, or when a move cannot be
    /// posted, the action goes on without the pointer.
    private func bringPointer(to resolved: Resolved, id: Int, at point: CGPoint, in snapshot: UISnapshot?, interrupted: String) async -> Resolution {
        guard environment.canPostEvents() else { return .target(resolved) }
        switch await glide(to: point) {
        case .arrived, .failed: break
        case .interrupted: return .outcome(.failed(interrupted))
        case .secureInput: return .outcome(Self.secureEventInputRefusal)
        }
        let found = resolve(id, in: snapshot)
        guard case .target(let current) = found else { return found }
        if case .outcome(let outcome) = verifiedVisibleCentre(of: current, id: id) { return .outcome(outcome) }
        return Task.isCancelled ? .outcome(.failed(interrupted)) : .target(current)
    }

    /// Check, move there, hover, check again, click: the pointer moves only onto a target that is on top.
    /// After the hover the element is found again (the way there takes time), and the button goes down
    /// right after the second hit-test, so an overlay revealed by the hover is caught.
    private func clickVisibleCentre(of resolved: Resolved, id: Int, in snapshot: UISnapshot?) async -> ActionOutcome {
        guard environment.canPostEvents() else { return Self.noPostingPermission }
        let point: CGPoint
        switch verifiedVisibleCentre(of: resolved, id: id) {
        case .outcome(let outcome): return outcome
        case .point(let verified): point = verified
        }
        let failure = ActionOutcome.failed(tr("clic non riuscito su #\(id)", "click failed on #\(id)"))
        if let stopped = await approach(point, interrupted: tr("clic interrotto", "click interrupted"), failure: failure) { return stopped }
        guard await environment.sleep(milliseconds: Self.hoverPauseMs) else { return .failed(tr("clic interrotto", "click interrupted")) }
        let current: Resolved
        switch resolve(id, in: snapshot) {
        case .outcome(let outcome): return outcome
        case .target(let found): current = found
        }
        switch environment.topmostElement(at: point, relativeTo: current.target) {
        case .target: break
        case .other: return stale(Self.elementCovered)
        case .unknown: return undone(tr("impossibile verificare cosa c'è sopra #\(id): azione annullata",
            "can’t check what is on top of #\(id): action canceled"))
        }
        return await environment.clickMouse(at: point) ? .ok : failure
    }

    // MARK: - Point clicks

    /// The row a point click was judged against, found again in the live UI.
    struct PointRow {
        let element: UIElement
        let target: ActionTarget
    }

    enum JudgedRowLookup {
        /// The table's row under the point, found again unchanged.
        case row(PointRow)
        /// No table, or no row of it under the point: only the process is checked.
        case none
        /// The row cannot be found again, or changed (role, label, frame within 40 pt).
        case stale
    }

    /// The row `PointClickRule` judges a point click against, revalidated before the cursor moves.
    func lookUpJudgedRow(at point: CGPoint, snapshot: UISnapshot?) -> JudgedRowLookup {
        guard let snapshot, let element = PointClickRule.judgedRow(at: point, in: snapshot) else { return .none }
        guard let lookup = environment.target(for: element, in: snapshot),
              !StaleTargetRule.isStale(expected: element, observed: lookup.target.observe()) else { return .stale }
        return .row(PointRow(element: element, target: lookup.target))
    }

    /// Check, move there, hover, check again, click — as for `#N`, with `PointClickRule` deciding what may
    /// be on top. The row is revalidated (role, label, frame within 40 pt) with each check.
    private func clickPoint(x: Int, y: Int, snapshot: UISnapshot?) async -> ActionOutcome {
        let point = CGPoint(x: x, y: y)
        guard isOnDisplay(point) else { return undone(tr("punto \(x),\(y) fuori dagli schermi", "point \(x),\(y) is off the screens")) }
        if let blocked = inputGate(snapshot) { return blocked }
        guard environment.canPostEvents() else { return Self.noPostingPermission }
        let row: PointRow?
        switch lookUpJudgedRow(at: point, snapshot: snapshot) {
        case .stale: return stale(Self.rowGone)
        case .none: row = nil
        case .row(let found): row = found
        }
        guard pointClickAllowed(at: point, row: row, snapshot: snapshot) else { return stale(Self.rowCovered) }
        let failure = ActionOutcome.failed(tr("clic non riuscito in \(x),\(y)", "click failed at \(x),\(y)"))
        if let stopped = await approach(point, interrupted: tr("clic interrotto", "click interrupted"), failure: failure) { return stopped }
        guard await environment.sleep(milliseconds: Self.hoverPauseMs) else { return .failed(tr("clic interrotto", "click interrupted")) }
        if let blocked = inputGate(snapshot) { return blocked }
        guard pointClickAllowed(at: point, row: row, snapshot: snapshot) else { return stale(Self.rowCovered) }
        return await environment.clickMouse(at: point) ? .ok : failure
    }

    /// Check, move there, hover, check again, click, with `PointExpectationRule` deciding: the live element at the
    /// point must still be the one judged (or still nothing identifiable). The live hit-test reads only
    /// the frontmost app (never OnlySky's windows or an excluded app); the snapshot, when given, must
    /// still be the frontmost process (`inputGate`, before moving and after the hover).
    private func clickPoint(x: Int, y: Int, snapshot: UISnapshot?, expected: UIElement?) async -> ActionOutcome {
        let point = CGPoint(x: x, y: y)
        guard isOnDisplay(point) else { return undone(tr("punto \(x),\(y) fuori dagli schermi", "point \(x),\(y) is off the screens")) }
        if let blocked = inputGate(snapshot) { return blocked }
        guard environment.canPostEvents() else { return Self.noPostingPermission }
        if let reason = PointExpectationRule.refusal(live: environment.liveHit(at: point), expected: expected) { return stale("point: \(reason)") }
        let failure = ActionOutcome.failed(tr("clic non riuscito in \(x),\(y)", "click failed at \(x),\(y)"))
        if let stopped = await approach(point, interrupted: tr("clic interrotto", "click interrupted"), failure: failure) { return stopped }
        guard await environment.sleep(milliseconds: Self.hoverPauseMs) else { return .failed(tr("clic interrotto", "click interrupted")) }
        if let blocked = inputGate(snapshot) { return blocked }
        if let reason = PointExpectationRule.refusal(live: environment.liveHit(at: point), expected: expected) { return stale("point: \(reason)") }
        return await environment.clickMouse(at: point) ? .ok : failure
    }

    func pointClickAllowed(at point: CGPoint, row: PointRow?, snapshot: UISnapshot?) -> Bool {
        // Found before the pointer set out, which can be a third of a second ago: it must still be that row.
        if let row, StaleTargetRule.isStale(expected: row.element, observed: row.target.observe()) { return false }
        // The snapshot's process (already checked to be frontmost); live frontmost if unknown.
        let expectedPID = snapshot.flatMap { environment.snapshotPID(for: $0) } ?? environment.frontmostReader.forStaleCheck()?.pid
        return PointClickRule.allowsClick(
            hit: environment.elementHit(at: point, row: row?.target),
            row: row.map { JudgedRow(role: $0.element.role, label: $0.element.label) },
            expectedPID: expectedPID
        )
    }

    private func type(_ text: String, into id: Int, in snapshot: UISnapshot?) async -> ActionOutcome {
        // Defence in depth: the gate also denies typing into secure fields.
        if let element = snapshot?.element(id), element.secure { return Self.secureRefusal }
        var resolved: Resolved
        switch resolve(id, in: snapshot) {
        case .outcome(let outcome): return outcome
        case .target(let target): resolved = target
        }
        guard !resolved.observed.secure else { return Self.secureRefusal }
        guard !text.isEmpty else { return .ok }
        // A field with something on top, or off screen, can still be typed into: the pointer just stays away.
        if case .point(let point) = verifiedVisibleCentre(of: resolved, id: id) {
            switch await bringPointer(to: resolved, id: id, at: point, in: snapshot, interrupted: tr("digitazione interrotta",
                "typing interrupted")) {
            case .outcome(let outcome): return outcome
            case .target(let current): resolved = current
            }
            guard !resolved.observed.secure else { return Self.secureRefusal }
        }
        let target = resolved.target
        // Single-line fields take the whole value (written to the verified element itself, so secure
        // keyboard input elsewhere does not matter); multi-line areas and web content get keystrokes
        // at the caret, so a document is never replaced by `type #N`.
        var focusAccepted: Bool?
        if ElementRoles.singleLineInputs.contains(resolved.observed.role), target.canSetValue() {
            focusAccepted = target.focus()
            if target.setValue(text) { return .ok }
        }

        // Keystrokes: refuse before any focus change or click while secure input is on.
        if let refusal = secureEventInputBlock() { return refusal }
        guard environment.canPostEvents() else { return Self.noPostingPermission }
        let accepted = focusAccepted ?? target.focus()
        // AX focus often reports success without moving focus: verify, and click if needed.
        var focus = accepted ? await focusReport(on: target, checks: Self.focusChecksAfterFocus) : nil
        let unverified = tr("focus non verificabile su #\(id): digitazione annullata", "can’t check the focus on #\(id): typing canceled")
        if focus?.relation != .target, focus?.secure != true {
            let clicked = await clickVisibleCentre(of: resolved, id: id, in: snapshot)
            guard clicked == .ok else { return clicked }
            focus = await focusReport(on: target, checks: Self.focusChecksAfterClick)
        }
        // Clicked by now: not a failure that did nothing.
        guard let focus else { return .failed(unverified) }
        guard !focus.secure else { return Self.secureRefusal }
        switch focus.relation {
        case .target: break
        case .other: return stale("focus elsewhere")
        case .unknown: return .failed(unverified)
        }
        if let refusal = secureInputRefusal() { return refusal }
        return await typeKeystrokes(text, snapshot: snapshot, failure: tr("digitazione non riuscita in #\(id)", "typing failed in #\(id)"))
    }

    /// One character at a time, checking secure keyboard input before each: if it comes on (focus
    /// moved to a password field, an app turned it on) typing stops and says how far it got. The same when the
    /// snapshot's app is no longer in front: the rest of the text is not for the one that is. The live read may wait
    /// for an app busy with what was just typed, so it is spaced (`frontReadSpacing`); between two of them NSWorkspace,
    /// which costs nothing, only says when to read again at once.
    private func typeKeystrokes(_ text: String, snapshot: UISnapshot?, failure: String) async -> ActionOutcome {
        let total = text.count
        var sent = 0
        var nextRead = environment.uptime()
        var workspacePID = environment.frontmostReader.workspace()?.pid
        for character in text {
            if environment.secureEventInputEnabled() {
                return sent == 0 ? Self.secureEventInputRefusal : Self.secureInputInterrupted(sent: sent, of: total)
            }
            let now = environment.uptime()
            let namedPID = environment.frontmostReader.workspace()?.pid
            if now >= nextRead || namedPID != workspacePID {
                if let reason = mismatchReason(snapshot) {
                    return sent == 0 ? stale(reason) : Self.otherAppInterrupted(sent: sent, of: total)
                }
                let read = environment.uptime()
                nextRead = read + (read - now) * Self.frontReadSpacing
                workspacePID = namedPID
            }
            guard await environment.typeText(String(character)) else { return .failed(failure) }
            sent += 1
        }
        return .ok
    }

    /// Reads the focused element up to `checks` times, until it is the target or a secure field.
    private func focusReport(on target: ActionTarget, checks: Int) async -> FocusReport? {
        var report: FocusReport?
        for attempt in 0..<max(checks, 1) {
            if attempt > 0, !(await environment.sleep(milliseconds: Self.focusPollIntervalMs)) { return report }
            report = environment.focusedElement(relativeTo: target)
            if let report, report.relation == .target || report.secure { return report }
        }
        return report
    }

    /// Any active display, including ones left of or above the main display (negative coordinates).
    func isOnDisplay(_ point: CGPoint) -> Bool {
        environment.displayBounds().contains { $0.contains(point) }
    }

    // MARK: - Keyboard and wheel

    private func key(_ chord: KeyChord, snapshot: UISnapshot?) async -> ActionOutcome {
        guard environment.canPostEvents() else { return Self.noPostingPermission }
        guard let key = await layoutKey(of: chord) else { return undone(tr("tasto sconosciuto: \(chord.key)", "unknown key: \(chord.key)")) }
        // The lookup may hop to the main thread: check again right before posting.
        if let blocked = inputGate(snapshot) { return blocked }
        let modifiers = chord.modifiers.union(key.modifiers)
        return await environment.pressKey(key.code, modifiers: modifiers) ? .ok : .failed(tr("tasto non inviato: \(chord.key)",
            "key not sent: \(chord.key)"))
    }

    /// An app that asks whether to save may not answer until it is told: its window is on the screen all the same.
    private func closeWindow(_ snapshot: UISnapshot?) -> ActionOutcome {
        if let blocked = inputGate(snapshot) { return blocked }
        switch environment.closeFocusedWindow() {
        case .ok, .uncertain: return .ok
        case .unsupported, nil: return undone(tr("la finestra davanti non ha un pulsante per chiuderla", "the window in front has no close button"))
        case .failed(let message): return .failed(message)
        }
    }

    /// Which key the chord is on this keyboard; nil: none.
    func layoutKey(of chord: KeyChord) async -> LayoutKey? {
        if chord.key.count == 1, let character = chord.key.lowercased().first {
            // With cmd held, layouts such as "Dvorak – QWERTY ⌘" switch to a different key layer.
            let holding: Set<Modifier> = chord.modifiers.contains(.cmd) ? [.cmd] : []
            if let key = await environment.layoutKey(for: character, holding: holding) { return key }
        }
        return KeyCodeMap.code(for: chord.key).map { LayoutKey(code: $0, modifiers: []) }
    }

    private func scroll(_ direction: ScrollDirection, amount: Int, modifiers: Set<Modifier>, snapshot: UISnapshot?) async -> ActionOutcome {
        guard environment.canPostEvents() else { return Self.noPostingPermission }
        let step = scrollPointsPerNotch
        let (dx, dy): (Int, Int)
        switch direction {
        case .up: (dx, dy) = (0, step)
        case .down: (dx, dy) = (0, -step)
        case .left: (dx, dy) = (step, 0)
        case .right: (dx, dy) = (-step, 0)
        }
        let cursor = environment.cursorLocation()
        let point = ScrollTarget.location(cursor: cursor, windowFrame: environment.focusedWindowFrame())
        if let blocked = inputGate(snapshot) { return blocked }
        // The wheel turns under the pointer. It stays where it is when that is over the window already, and
        // keeps away from what `movePointer` may not touch (the scroll itself is delivered as always).
        if let point, point != cursor, isOnDisplay(point), environment.liveHit(at: point) != .refused {
            switch await glide(to: point) {
            case .arrived, .failed: break
            case .interrupted: return .failed(tr("scorrimento interrotto", "scrolling interrupted"))
            case .secureInput: return Self.secureEventInputRefusal
            }
        }
        for _ in 0..<min(amount, Self.maxScrollNotches) {
            // Re-checked before every notch: a scroll must not continue into an app that came forward,
            // nor once secure input is on.
            if let blocked = inputGate(snapshot) { return blocked }
            guard await environment.scroll(deltaX: dx, deltaY: dy, at: point, modifiers: modifiers) else {
                return .failed(tr("scorrimento non riuscito", "scrolling failed"))
            }
        }
        return .ok
    }
}

/// Where a scroll is delivered: the cursor if it is over the focused window, else the window centre.
enum ScrollTarget {
    static func location(cursor: CGPoint?, windowFrame: CGRect?) -> CGPoint? {
        guard let windowFrame else { return nil }
        if let cursor, windowFrame.contains(cursor) { return cursor }
        return CGPoint(x: windowFrame.midX, y: windowFrame.midY)
    }
}

/// Whether an element found on screen is the target or inside it: walks up at most `maxLevels`
/// parents from `element` looking for `target`.
enum TargetAncestry {
    static let maxLevels = 12

    static func relation<Element>(
        of element: Element,
        to target: Element,
        maxLevels: Int = TargetAncestry.maxLevels,
        parent: (Element) -> Element?,
        same: (Element, Element) -> Bool
    ) -> TargetRelation {
        var current = element
        for level in 0...max(maxLevels, 0) {
            if same(current, target) { return .target }
            guard level < maxLevels, let next = parent(current) else { break }
            current = next
        }
        return .other
    }
}

/// The two places the frontmost application can be read from, and which one each user may trust.
struct FrontmostReader: Sendable {
    /// Live, from Accessibility (the system-wide focused application).
    let accessibility: @Sendable () -> FrontmostApp?
    /// `NSWorkspace.frontmostApplication`: refreshed only while the main run loop spins.
    let workspace: @Sendable () -> FrontmostApp?
    /// Asked of the app itself, live: is it the one in front?
    var saysItIsInFront: @Sendable (pid_t) -> Bool = { _ in false }

    /// For the snapshot: live if possible, else NSWorkspace (a table is still useful).
    func forSnapshot() -> FrontmostApp? { accessibility() ?? workspace() }

    /// For the actor's stale check: live only. Nil means "cannot verify", which the actor treats as
    /// stale; a possibly outdated NSWorkspace value is never used on its own. An app whose windows are all in the Dock may be in
    /// front with Accessibility naming none: then the one NSWorkspace names counts if it says so itself.
    func forStaleCheck() -> FrontmostApp? {
        accessibility() ?? workspace().flatMap { saysItIsInFront($0.pid) ? $0 : nil }
    }
}

/// Why the last action was refused, until the next one starts.
final class LastRefusal: Sendable {
    private let stored = OSAllocatedUnfairLock<(reason: String?, didNothing: Bool)>(initialState: (nil, false))

    var reason: String? {
        get { stored.withLock { $0.reason } }
        set { stored.withLock { $0.reason = newValue } }
    }

    /// It failed, surely before anything was done.
    var didNothing: Bool {
        get { stored.withLock { $0.didNothing } }
        set { stored.withLock { $0.didNothing = newValue } }
    }

    func reset() { stored.withLock { $0 = (nil, false) } }
}
