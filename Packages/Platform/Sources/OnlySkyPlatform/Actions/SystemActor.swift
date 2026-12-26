import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import OnlySkyContract

/// `UIActing` on the real system.
///
/// `press` → AXPress (click if the element has no AXPress); `click` → CGEvent mouse events at the
/// centre of the element's visible part; `type` → AXValue for single-line fields whose value is
/// settable, otherwise Unicode keyboard events once focus is verified on the target; `key` → key code
/// (current layout, with the shift/option a character needs; ANSI table for named keys); `scroll` →
/// pixel wheel events, `scrollPointsPerNotch` per notch; `open` → NSWorkspace, app resolved by
/// normalized name, slightly misheard ones included (`AppResolver`); `wait` → sleep (≤ 5000 ms); `say`/`ask`/`escalate`/`done` → no effect.
/// `pointerClick` → right/middle/left button, 1–3 clicks (click state 1…N, a quarter of the system
/// double-click interval apart, ≤ 70 ms), modifiers as flags on the clicks; `drag` → left button down at
/// the start, 10–30 drag steps, release at the end (≤ 590 ms), never leaving the button down;
/// `movePointer` → the pointer alone (hover). All three hit-test like `click x y`. `stroke` → the same button along a path, or held
/// still; `holdKey` → a key down, repeated as a keyboard does, and up: both within `GestureLimits`, neither ever left pressed.
/// A drag or a stroke may end in another app (`dropPlace(at:)`).
///
/// Before each of these, and before AXPress, `type #N` and a scroll in a window the pointer is not over, the
/// real pointer travels to the target in view (`PointerMotion.glide`: 120–320 ms along a straight line, one
/// mouse-moved event about every 8 ms, the last exactly on the target), twice that with `.calm`, or jumps there with `.jump`. It
/// sets out only after the first hit-test, and what was found is found and hit-tested again once it is there.
/// Cancelling the task, or secure keyboard input coming on, stops it on the way with nothing clicked.
///
/// With a snapshot, every input action first checks that the snapshot's process is still frontmost
/// (read live from Accessibility); `#N` is read again (role, label, 40 pt) and must be the topmost
/// element at its visible centre (system-wide hit-test); `click x y` hits the point the same way and
/// requires the snapshot's process and the judged row there (`PointClickRule`, matched to the row's
/// registered Accessibility element); otherwise `.staleTarget`. For web pages, where the table's rows
/// rarely describe what is under a point, `liveElement(at:)` reads the element there live and
/// `perform(_:snapshot:expectedAtPoint:)` clicks only if that same element is still there. Typing is refused
/// into secure fields; while secure keyboard input is on (the event tap cannot hear double Escape
/// then) every input action is refused, `open` and `wait` excepted. Every posted event carries
/// `SyntheticEventMarker.userData`, so `EventTapMonitor` ignores it.
/// Needs Accessibility permission: without it (checked with `CGPreflightPostEventAccess`, never
/// prompting) actions that post events return `.failed` instead of being silently dropped.
public struct SystemActor: UIActing {
    let performer: ActionPerformer

    /// `pointerMotion`: whether the real pointer travels to its targets in view (the default) or jumps; asked again at each target.
    public init(scrollPointsPerNotch: Int = 80, pointerMotion: @escaping @autoclosure @Sendable () -> PointerMotion = .glide) {
        performer = ActionPerformer(
            environment: SystemActorEnvironment(), scrollPointsPerNotch: scrollPointsPerNotch, pointerMotion: pointerMotion()
        )
    }

    /// `excludedBundleIDs`: apps whose elements `liveElement(at:)` never reads and where an expected
    /// point click never lands (matching as `SafetyPolicy`: case-insensitive, helpers included).
    /// OnlySky's own windows are always excluded (by process).
    public init(scrollPointsPerNotch: Int = 80, excludedBundleIDs: Set<String>, pointerMotion: @escaping @autoclosure @Sendable () -> PointerMotion = .glide) {
        performer = ActionPerformer(
            environment: SystemActorEnvironment(excludedBundleIDs: excludedBundleIDs),
            scrollPointsPerNotch: scrollPointsPerNotch,
            pointerMotion: pointerMotion()
        )
    }

    /// How the real pointer reaches its targets.
    public var pointerMotion: PointerMotion { performer.pointerMotion }

    public func perform(_ action: Action, snapshot: UISnapshot?) async -> ActionOutcome {
        await performer.perform(action, snapshot: snapshot)
    }

    /// As `perform(_:snapshot:)`, except `click x y`, which is checked against `expectedAtPoint`: what
    /// the gate judged at that point, from `liveElement(at:)` (nil = nothing identifiable there).
    /// Right before moving and again after the hover pause, the live element at the point must match
    /// it (same role and label, frame within 40 pt, same secure flag); with nil, it must still be
    /// nothing identifiable or a plain unlabeled container (group, web area, scroll area, row, cell,
    /// …), never a labelled control, text or field. Otherwise `.staleTarget`, nothing clicked. The
    /// other denies stay: secure keyboard input on, the snapshot's process no longer frontmost or its
    /// table evicted, an excluded app or OnlySky's own window at the point, no posting permission.
    ///
    /// `pointerClick` (right, middle, double, triple, modifier-clicks) follows the same rules. This is
    /// `perform(_:snapshot:expectedAtPoint:expectedAtDrop:)` with `expectedAtDrop` nil: for a `drag`,
    /// `expectedAtPoint` is the dragged item and the drop target must be nothing identifiable — judge
    /// the drop target and pass it with the four-argument form instead.
    public func perform(_ action: Action, snapshot: UISnapshot?, expectedAtPoint: UIElement?) async -> ActionOutcome {
        await performer.perform(action, snapshot: snapshot, expectedAtPoint: expectedAtPoint)
    }

    /// The point actions checked against what the gate judged by live hit-test (`liveElement(at:)`, nil =
    /// nothing identifiable), as `click x y` is in `perform(_:snapshot:expectedAtPoint:)`:
    /// - `click x y` and `pointerClick` against `expectedAtPoint`;
    /// - `drag` with both ends checked, before moving and again right before the button goes down: the
    ///   dragged item against `expectedAtPoint`, the drop target against `expectedAtDrop`; if either
    ///   changed, no button goes down. The drop point is checked once more right before the release
    ///   (an overlay that appears only while dragging is not dropped on: `.staleTarget`). Once the
    ///   button is down it always comes up: if anything fails or the task is cancelled mid-drag, the
    ///   pointer goes back to the start and is released there without modifiers, so nothing is dropped
    ///   along the way.
    /// - `movePointer` needs no expectation; it is refused over an excluded app, OnlySky's own windows
    ///   and other processes than the frontmost app.
    /// Every other action as in `perform(_:snapshot:)`. Modifiers are flags on the gesture's own events,
    /// never keys held down; every event carries OnlySky's marker, so the event tap ignores it.
    public func perform(_ action: Action, snapshot: UISnapshot?, expectedAtPoint: UIElement?, expectedAtDrop: UIElement?) async -> ActionOutcome {
        await performer.perform(action, snapshot: snapshot, expectedAtPoint: expectedAtPoint, expectedAtDrop: expectedAtDrop)
    }

    /// The screen points `perform` will hit-test for `action` (global points), worked out without
    /// performing or hit-testing anything, so the host can clear its own overlays (bar, cursor) from
    /// them first — OnlySky's windows at a hit-tested point make the action stale. The point of
    /// `click x y`, `pointerClick` and `movePointer`; both ends of a `drag`; for `press`, `click #N` and
    /// `type #N`, the centre of the element's visible part a click would use. Empty when the action
    /// stops before any hit-test (off screen, a click count outside 1–3, an element missing, changed
    /// or evicted, an action without a hit-test) and for the table of an excluded app or of OnlySky
    /// itself. Secure input and the frontmost app, which can change before `perform`, do not hide them.
    public func hitTestPoints(for action: Action, snapshot: UISnapshot?) async -> [CGPoint] {
        performer.hitTestPoints(for: action, snapshot: snapshot)
    }

    /// The element under `point` (global screen points, as for `click x y`) by live hit-test, as a
    /// table row would show it (role, cleaned and clipped label and value, frame, flags, `secure`, no
    /// value for secure fields), with `id` 0. When the hit is text or an image inside a control, the
    /// control (within 3 levels, below the web area or window). Nil when nothing identifiable is there
    /// (hit-test failed, only the window or application) and for anything outside the frontmost app,
    /// in OnlySky's own windows or in an excluded app. One hit-test and a few attribute reads.
    public func liveElement(at point: CGPoint) async -> UIElement? {
        performer.liveElement(at: point)
    }

    /// Whose window is on top at `point`, for the end of a drag or of a stroke; of another app than the one in front, its name too, what
    /// is identifiable there and the window.
    public func dropPlace(at point: CGPoint) async -> DropPlace {
        performer.dropPlace(at: point)
    }

    /// A `drag` or a `stroke` that ends on `drop`, in another app. The app, its window and the element there are checked like the
    /// dragged item before the button goes down, and once more right before the release: a change takes the item back to its start.
    /// `anywhereInWindow`: that last time the app and the window are enough (the owner approved the drop there, and the page shows
    /// where to drop only meanwhile). While the button is down that app may come to the front, as it does under a drag.
    public func perform(
        _ action: Action, snapshot: UISnapshot?, expectedAtPoint: UIElement?, drop: DropSpot, anywhereInWindow: Bool
    ) async -> ActionOutcome {
        await performer.perform(action, snapshot: snapshot, expectedAtPoint: expectedAtPoint, end: .otherApp(drop, anywhereInWindow: anywhereInWindow))
    }

    /// Why the last action was answered `.staleTarget`, for the journal: a few fixed words and Accessibility roles, nothing of what is
    /// written on the screen. Nil after an action that was not.
    public func lastRefusal() async -> String? { performer.lastRefusal }

    /// The last action was answered `.failed` before anything was posted or asked of the app, and not for a missing permission or a
    /// password field: something else may be tried. False when that is not certain.
    public func lastFailureDidNothing() async -> Bool { performer.lastFailureDidNothing }

    /// Whether secure keyboard input is on right now. While it is, every input action is refused
    /// (`SecureInputProbe.refusalMessage`): a session can check this before starting an act-mode turn.
    public var isSecureInputActive: Bool { SecureInputProbe.system.isEnabled }

    /// How many recent snapshots (read by `AXUIReader`, process-wide) keep their elements for acting.
    /// An input action against an older snapshot answers `.staleTarget` with nothing posted.
    public static let retainedSnapshotCount = 4
}

final class SystemActorEnvironment: ActorEnvironment, @unchecked Sendable {
    private let registry: ElementRegistry<SystemAXNode>
    private let poster = EventPoster()
    private let catalog = ApplicationCatalog.shared
    private let secureInput: SecureInputProbe
    let sound: any SoundSystem = SystemSound()
    /// Normalized (`CaptureExclusion.normalize`).
    private let excludedBundleIDs: Set<String>

    init(
        registry: ElementRegistry<SystemAXNode> = SharedElementRegistry.shared,
        secureInput: SecureInputProbe = .system,
        excludedBundleIDs: Set<String> = []
    ) {
        self.registry = registry
        self.secureInput = secureInput
        self.excludedBundleIDs = CaptureExclusion.normalize(excludedBundleIDs)
        SystemAccessibility.configure()
        catalog.warmUp()
    }

    func canPostEvents() -> Bool {
        CGPreflightPostEventAccess()
    }

    var frontmostReader: FrontmostReader { .system }

    func snapshotPID(for snapshot: UISnapshot) -> pid_t? {
        registry.record(for: SnapshotKey(snapshot))?.pid
    }

    func snapshotRetention(_ snapshot: UISnapshot) -> SnapshotRetention {
        registry.retention(of: SnapshotKey(snapshot))
    }

    /// An excluded app's table (as `liveHit(at:)` refuses its elements) or OnlySky's own.
    func refusesApp(of snapshot: UISnapshot) -> Bool {
        if CaptureExclusion.isExcluded(bundleID: snapshot.bundleID, by: excludedBundleIDs) { return true }
        return snapshotPID(for: snapshot) == ProcessInfo.processInfo.processIdentifier
    }

    /// Only the element retained for that row. There is no fallback by position: whatever sits at an
    /// old frame now (the neighbouring row of a changed list) is never acted on, so an unknown or
    /// evicted snapshot gives nil and the action is stale.
    func target(for element: UIElement, in snapshot: UISnapshot) -> TargetLookup? {
        registry.record(for: SnapshotKey(snapshot))?.elements[element.id].map { TargetLookup(target: $0.node, clip: $0.clip) }
    }

    func topmostElement(at point: CGPoint, relativeTo target: ActionTarget) -> TargetRelation {
        guard let node = target as? SystemAXNode, let hit = SystemAccessibility.element(at: point) else { return .unknown }
        return SystemAccessibility.relation(of: hit, to: node.element)
    }

    func liveHit(at point: CGPoint) -> LiveHit {
        LiveElementReader.settled(
            read: { readHit(at: point) },
            pause: { usleep(40_000) },
            now: { ProcessInfo.processInfo.systemUptime },
            frontAppIsOnTop: {
                guard let front = frontmostReader.forStaleCheck(), front.pid != ProcessInfo.processInfo.processIdentifier,
                      !CaptureExclusion.isExcluded(bundleID: front.bundleID, by: excludedBundleIDs) else { return false }
                return ListedWindow.owner(at: point, in: ListedWindow.onScreen(), displays: displayBounds()) == front.pid
            }
        )
    }

    func dropHit(at point: CGPoint, besides front: pid_t?) -> DropHit {
        // The image of what is being dragged is a window too, right under the pointer.
        let windows = ListedWindow.onScreen().filter { $0.layer != ListedWindow.draggedImageLayer }
        let top = ListedWindow.top(at: point, in: windows, displays: displayBounds())
        return DropReader.read(
            hit: SystemAccessibility.element(at: point).map { SystemAXNode($0) },
            top: top,
            pid: Self.pid,
            parent: { SystemAccessibility.parent(of: $0.element).map { SystemAXNode($0) } },
            window: Self.window,
            app: Self.dropApp,
            live: { app in
                LiveElementReader.settled(
                    read: { readHit(at: point, of: app) }, pause: { usleep(40_000) }, now: { ProcessInfo.processInfo.systemUptime },
                    frontAppIsOnTop: { top?.ownerPID == app.pid }
                )
            },
            besides: front,
            ownPID: ProcessInfo.processInfo.processIdentifier,
            excludedBundleIDs: excludedBundleIDs
        )
    }

    /// The Dock is no app one works in, but it holds the Trash, folders and apps to drop on.
    private static func dropApp(_ pid: pid_t) -> FrontmostApp? {
        if let app = SystemFrontWindow.regularApp(pid) { return app }
        guard let dock = NSRunningApplication(processIdentifier: pid), dock.bundleIdentifier == DropReader.dockBundleID else { return nil }
        return FrontmostApp(name: dock.localizedName ?? "Dock", bundleID: DropReader.dockBundleID, pid: pid)
    }

    private static func pid(of node: SystemAXNode) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(node.element, &pid) == .success && pid > 0 ? pid : nil
    }

    private static func window(of node: SystemAXNode) -> SystemAXNode? {
        if SystemAXNode.role(of: node.element).role == "AXWindow" { return node }
        guard let window = node.copyAttribute(kAXWindowAttribute), CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        return SystemAXNode(window as! AXUIElement)
    }

    private func readHit(at point: CGPoint) -> LiveHit { readHit(at: point, of: frontmostReader.forStaleCheck()) }

    private func readHit(at point: CGPoint, of app: FrontmostApp?) -> LiveHit {
        LiveElementReader.read(
            hit: SystemAccessibility.element(at: point).map { SystemAXNode($0) },
            at: point,
            pid: Self.pid,
            parent: { node in SystemAccessibility.parent(of: node.element).map { SystemAXNode($0) } },
            frontmost: app,
            ownPID: ProcessInfo.processInfo.processIdentifier,
            excludedBundleIDs: excludedBundleIDs
        )
    }

    func elementHit(at point: CGPoint, row: ActionTarget?) -> PointHit? {
        guard let hit = SystemAccessibility.element(at: point) else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(hit, &pid) == .success, pid > 0 else { return nil }
        guard let row = (row as? SystemAXNode)?.element else { return PointHit(pid: pid, relation: .outside) }
        // Another process cannot be inside the row: no need to walk up its hierarchy.
        var rowPID: pid_t = 0
        guard AXUIElementGetPid(row, &rowPID) == .success, rowPID == pid else { return PointHit(pid: pid, relation: .outside) }
        let relation = RowPath.relation(
            of: hit,
            to: row,
            parent: SystemAccessibility.parent(of:),
            same: { CFEqual($0, $1) },
            describe: SystemAccessibility.hitElement(_:)
        )
        return relation.map { PointHit(pid: pid, relation: $0) }
    }

    func focusedElement(relativeTo target: ActionTarget) -> FocusReport? {
        guard let node = target as? SystemAXNode, let focused = SystemAccessibility.focusedElement() else { return nil }
        let (role, subrole) = SystemAXNode.role(of: focused)
        return FocusReport(
            relation: SystemAccessibility.relation(of: focused, to: node.element),
            secure: ElementRoles.isSecure(role: role ?? "", subrole: subrole)
        )
    }

    func secureEventInputEnabled() -> Bool {
        secureInput.isEnabled
    }

    func secureInputState() -> SecureInputState {
        // On whenever a password field has keyboard focus in any app (or an app such as Terminal with
        // "Secure Keyboard Entry" asks for it).
        if secureInput.isEnabled { return .secureEventInput }
        guard let focused = SystemAccessibility.focusedElement() else { return .none }
        let (role, subrole) = SystemAXNode.role(of: focused)
        return ElementRoles.isSecure(role: role ?? "", subrole: subrole) ? .focusedSecureField : .none
    }

    func displayBounds() -> [CGRect] { ListedWindow.activeDisplays() }

    func cursorLocation() -> CGPoint? {
        CGEvent(source: nil)?.location
    }

    func focusedWindowFrame() -> CGRect? {
        guard let app = frontmostApplicationElement(),
              let window = SystemAXNode(app.element).copyAttribute(kAXFocusedWindowAttribute),
              CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        return SystemAXNode.frame(of: window as! AXUIElement)
    }

    func closeFocusedWindow() -> PressResult? {
        guard let app = frontmostApplicationElement(), let window = SystemAXNode(app.element).copyAttribute(kAXFocusedWindowAttribute),
              CFGetTypeID(window) == AXUIElementGetTypeID(),
              let button = SystemAXNode(window as! AXUIElement).copyAttribute(kAXCloseButtonAttribute), CFGetTypeID(button) == AXUIElementGetTypeID() else { return nil }
        return SystemAXNode(button as! AXUIElement).press()
    }

    func layoutKey(for character: Character, holding: Set<Modifier>) async -> LayoutKey? {
        // Text Input Sources must be used on the main thread in a UI application.
        await MainActor.run { KeyboardLayout.key(for: character, holding: holding) }
    }

    func moveMouse(to point: CGPoint, from previous: CGPoint?) async -> Bool { poster.move(to: point, from: previous) }
    func postPointer(_ event: PointerEvent) async -> Bool { poster.post(event) }
    func doubleClickInterval() async -> TimeInterval { await MainActor.run { NSEvent.doubleClickInterval } }
    func clickMouse(at point: CGPoint) async -> Bool { poster.click(at: point) }
    func typeText(_ text: String) async -> Bool { await poster.type(text) }
    func pressKey(_ code: CGKeyCode, modifiers: Set<Modifier>) async -> Bool { poster.key(code, flags: EventPoster.flags(for: modifiers)) }
    func postKey(_ event: KeyEvent) async -> Bool { poster.post(event) }
    func scroll(deltaX: Int, deltaY: Int, at point: CGPoint?, modifiers: Set<Modifier>) async -> Bool {
        await poster.scroll(deltaX: deltaX, deltaY: deltaY, at: point, flags: EventPoster.flags(for: modifiers))
    }

    func sleep(milliseconds: Int) async -> Bool {
        do {
            try await Task.sleep(nanoseconds: UInt64(max(milliseconds, 0)) * 1_000_000)
            return true
        } catch {
            return false
        }
    }

    func uptime() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    func sleep(until uptime: TimeInterval) async -> Bool {
        let remaining = uptime - self.uptime()
        guard remaining > 0 else { return !Task.isCancelled }
        do {
            // No tolerance: by default the system may wake a sleeper late, to group timers together.
            try await Task.sleep(for: .seconds(remaining), tolerance: .zero, clock: .suspending)
            return true
        } catch {
            return false
        }
    }

    func applicationCandidates() -> [AppCandidate] { catalog.candidates() }

    func activate(_ app: AppCandidate) async -> Bool {
        if let url = app.url {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            do {
                _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
                return true
            } catch {
                return false
            }
        }
        if let bundleID = app.bundleID, let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            return running.activate(options: [])
        }
        return false
    }

    private func frontmostApplicationElement() -> (element: AXUIElement, bundleID: String)? {
        guard let app = FrontmostReader.system.forSnapshot() else { return nil }
        let element = AXUIElementCreateApplication(app.pid)
        AXUIElementSetMessagingTimeout(element, SystemAXNode.readTimeout)
        return (element, app.bundleID)
    }
}

/// Posts synthetic input. Every event is marked with `SyntheticEventMarker.userData`.
struct EventPoster: Sendable {
    static func flags(for modifiers: Set<Modifier>) -> CGEventFlags {
        var flags: CGEventFlags = []
        for modifier in modifiers {
            switch modifier {
            case .cmd: flags.insert(.maskCommand)
            case .shift: flags.insert(.maskShift)
            case .alt: flags.insert(.maskAlternate)
            case .ctrl: flags.insert(.maskControl)
            case .fn: flags.insert(.maskSecondaryFn)
            }
        }
        return flags
    }

    private func source() -> CGEventSource? { Self.makeSource() }

    /// A private-state source: the user's physically held modifiers do not leak into posted events. The
    /// owner's own keyboard and mouse stay live meanwhile: a source may hold local events back for 0.25 s
    /// after each post, and a glide is a long run of posts during which double Escape must get through.
    static func makeSource() -> CGEventSource? {
        guard let source = CGEventSource(stateID: .privateState) else { return nil }
        source.userData = SyntheticEventMarker.userData
        let everything: CGEventFilterMask = [.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents]
        source.setLocalEventsFilterDuringSuppressionState(everything, state: .eventSuppressionStateSuppressionInterval)
        source.setLocalEventsFilterDuringSuppressionState(everything, state: .eventSuppressionStateRemoteMouseDrag)
        source.localEventsSuppressionInterval = 0
        return source
    }

    private func post(_ event: CGEvent) {
        event.setIntegerValueField(.eventSourceUserData, value: SyntheticEventMarker.userData)
        OwnPresses.shared.note(event)
        event.post(tap: .cghidEventTap)
    }

    private func pause(milliseconds: UInt64) async {
        try? await Task.sleep(nanoseconds: milliseconds * 1_000_000)
    }

    /// Moves the pointer to `point` (one mouse-moved event), with the distance from `previous` as deltas.
    func move(to point: CGPoint, from previous: CGPoint?) -> Bool {
        guard let move = Self.makeEvent(.move(to: point), previous: previous, source: source()) else { return false }
        post(move)
        return true
    }

    /// Left button down and up at `point`, back to back: nothing can appear between the last check
    /// and the click.
    func click(at point: CGPoint) -> Bool {
        let source = source()
        guard let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left)
        else { return false }
        for event in [down, up] {
            event.flags = []
            event.setIntegerValueField(.mouseEventClickState, value: 1)
        }
        post(down)
        post(up)
        return true
    }

    /// The CGEvent for `pointer`, not posted: event type and button number (middle = other button 2),
    /// click state and modifier flags (a move gets neither), OnlySky's marker, and for moves and drag
    /// steps the distance from `previous` (apps that track deltas rather than positions see the motion).
    static func makeEvent(_ pointer: PointerEvent, previous: CGPoint? = nil, source: CGEventSource? = nil) -> CGEvent? {
        let (type, button) = eventType(of: pointer)
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: pointer.location, mouseButton: button) else {
            return nil
        }
        event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button.rawValue))
        if pointer.kind == .moved {
            event.flags = []
        } else {
            event.flags = flags(for: pointer.modifiers)
            event.setIntegerValueField(.mouseEventClickState, value: Int64(pointer.clickState))
        }
        if let previous, pointer.kind == .moved || pointer.kind == .dragged {
            // Whole points at both ends, so the small steps of a glide add up to the whole way.
            event.setIntegerValueField(.mouseEventDeltaX, value: Int64(pointer.location.x.rounded() - previous.x.rounded()))
            event.setIntegerValueField(.mouseEventDeltaY, value: Int64(pointer.location.y.rounded() - previous.y.rounded()))
        }
        event.setIntegerValueField(.eventSourceUserData, value: SyntheticEventMarker.userData)
        return event
    }

    private static func eventType(of pointer: PointerEvent) -> (CGEventType, CGMouseButton) {
        switch (pointer.kind, pointer.button) {
        case (.moved, _): return (.mouseMoved, .left)
        case (.down, .left): return (.leftMouseDown, .left)
        case (.up, .left): return (.leftMouseUp, .left)
        case (.dragged, .left): return (.leftMouseDragged, .left)
        case (.down, .right): return (.rightMouseDown, .right)
        case (.up, .right): return (.rightMouseUp, .right)
        case (.dragged, .right): return (.rightMouseDragged, .right)
        case (.down, .middle): return (.otherMouseDown, .center)
        case (.up, .middle): return (.otherMouseUp, .center)
        case (.dragged, .middle): return (.otherMouseDragged, .center)
        }
    }

    /// Posts one pointer event; the deltas are measured from where the cursor is now.
    func post(_ pointer: PointerEvent) -> Bool {
        let previous = CGEvent(source: nil)?.location
        guard let event = Self.makeEvent(pointer, previous: previous, source: source()) else { return false }
        post(event)
        return true
    }

    /// One key press per character; newline → Return, tab → Tab. Stops if the task is cancelled.
    func type(_ text: String) async -> Bool {
        for character in text {
            if Task.isCancelled { return false }
            let posted: Bool
            switch character {
            case "\n", "\r", "\r\n": posted = key(CGKeyCode(kVK_Return), flags: [])
            case "\t": posted = key(CGKeyCode(kVK_Tab), flags: [])
            default: posted = unicode(String(character))
            }
            guard posted else { return false }
            await pause(milliseconds: 3)
        }
        return true
    }

    private func unicode(_ text: String) -> Bool {
        let units = Array(text.utf16)
        let source = source()
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else { return false }
        for event in [down, up] {
            event.flags = []
            units.withUnsafeBufferPointer { buffer in
                event.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: buffer.baseAddress)
            }
            post(event)
        }
        return true
    }

    func key(_ code: CGKeyCode, flags: CGEventFlags) -> Bool {
        let source = source()
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else { return false }
        down.flags = flags
        up.flags = flags
        post(down)
        post(up)
        return true
    }

    /// The CGEvent for `key`, not posted.
    static func makeEvent(_ key: KeyEvent, source: CGEventSource? = nil) -> CGEvent? {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: key.code, keyDown: key.kind != .up) else { return nil }
        event.flags = flags(for: key.modifiers)
        event.setIntegerValueField(.keyboardEventAutorepeat, value: key.kind == .again ? 1 : 0)
        event.setIntegerValueField(.eventSourceUserData, value: SyntheticEventMarker.userData)
        return event
    }

    func post(_ key: KeyEvent) -> Bool {
        guard let event = Self.makeEvent(key, source: source()) else { return false }
        post(event)
        return true
    }

    /// One wheel notch, not posted.
    static func makeScroll(deltaX: Int, deltaY: Int, at point: CGPoint?, flags: CGEventFlags, source: CGEventSource? = nil) -> CGEvent? {
        guard let event = CGEvent(
            scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
            wheel1: Int32(clamping: deltaY), wheel2: Int32(clamping: deltaX), wheel3: 0
        ) else { return nil }
        if let point { event.location = point }
        // Set even when empty: what the owner happens to hold down is not part of it.
        event.flags = flags
        return event
    }

    /// One wheel notch in pixels (positive deltaY = up, positive deltaX = left), at `point` if given.
    func scroll(deltaX: Int, deltaY: Int, at point: CGPoint?, flags: CGEventFlags) async -> Bool {
        guard let event = Self.makeScroll(deltaX: deltaX, deltaY: deltaY, at: point, flags: flags, source: source()) else { return false }
        post(event)
        await pause(milliseconds: 12)
        return true
    }
}

/// Reverse lookup in the current keyboard layout: which key, with which of shift/option, produces a
/// character (`LayoutSearch` over `UCKeyTranslate`). Dead keys are skipped: pressing them would
/// start an accent sequence instead of producing the character.
@MainActor
enum KeyboardLayout {
    static func key(for character: Character, holding: Set<Modifier> = []) -> LayoutKey? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        let keyboardType = UInt32(LMGetKbdType())
        return bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) { layout -> LayoutKey? in
            LayoutSearch.key(for: character, holding: holding) { code, modifiers in
                var modifierState: UInt32 = 0
                if modifiers.contains(.cmd) { modifierState |= UInt32(cmdKey >> 8) & 0xFF }
                if modifiers.contains(.shift) { modifierState |= UInt32(shiftKey >> 8) & 0xFF }
                if modifiers.contains(.alt) { modifierState |= UInt32(optionKey >> 8) & 0xFF }
                var deadKeyState: UInt32 = 0
                var length = 0
                var characters = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    layout, code, UInt16(kUCKeyActionDown), modifierState, keyboardType,
                    0, &deadKeyState, characters.count, &length, &characters
                )
                guard status == noErr, deadKeyState == 0, length > 0 else { return nil }
                return String(utf16CodeUnits: characters, count: length)
            }
        }
    }
}

/// Installed applications (/Applications, /System/Applications, ~/Applications and one level of
/// subfolders, plus Finder) merged with running regular apps. The disk scan is cached for 60 s.
/// Apps with the hidden flag count: on macOS 27 `/Applications/Safari.app` is a hidden link into the
/// system's cryptex. Names starting with a dot and hidden folders do not.
final class ApplicationCatalog: @unchecked Sendable {
    static let cacheLifetime: TimeInterval = 60
    /// One disk scan serves everything that resolves names: the actor's `open` and `DefaultBrowser`.
    static let shared = ApplicationCatalog()

    private let lock = NSLock()
    private var cache: (date: Date, apps: [AppCandidate])?

    func warmUp() {
        DispatchQueue.global(qos: .utility).async { [self] in _ = installed() }
    }

    func candidates() -> [AppCandidate] {
        var apps = installed()
        for running in NSWorkspace.shared.runningApplications where running.activationPolicy == .regular {
            let name = running.localizedName ?? ""
            if let index = apps.firstIndex(where: { candidate in
                (running.bundleIdentifier != nil && candidate.bundleID == running.bundleIdentifier)
                    || (running.bundleURL != nil && candidate.url?.standardizedFileURL == running.bundleURL?.standardizedFileURL)
            }) {
                let existing = apps[index]
                apps[index] = AppCandidate(names: Self.unique(existing.names + [name]), url: existing.url, bundleID: existing.bundleID, isRunning: true)
            } else if !name.isEmpty {
                apps.append(AppCandidate(names: [name], url: running.bundleURL, bundleID: running.bundleIdentifier, isRunning: true))
            }
        }
        return apps
    }

    private func installed() -> [AppCandidate] {
        lock.lock()
        defer { lock.unlock() }
        if let cache, Date().timeIntervalSince(cache.date) < Self.cacheLifetime { return cache.apps }
        let apps = Self.scan()
        cache = (Date(), apps)
        return apps
    }

    static func scan() -> [AppCandidate] {
        scan(
            roots: [
                URL(fileURLWithPath: "/Applications"),
                URL(fileURLWithPath: "/System/Applications"),
                FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
            ],
            extras: [URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")]
        )
    }

    /// The apps in `roots` and one level of their subfolders, then `extras`. An app that is a link keeps the
    /// link's URL (what the Finder shows, and `openApplication` follows it) and is listed once however
    /// many ways lead to it.
    static func scan(roots: [URL], extras: [URL]) -> [AppCandidate] {
        let fileManager = FileManager.default
        var seen = Set<String>()
        var result: [AppCandidate] = []

        func add(_ url: URL) {
            guard url.pathExtension == "app", fileManager.fileExists(atPath: url.path),
                  seen.insert(url.resolvingSymlinksInPath().path).inserted else { return }
            let bundle = Bundle(url: url)
            var names = [url.deletingPathExtension().lastPathComponent, fileManager.displayName(atPath: url.path)]
            if let displayName = bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String { names.append(displayName) }
            names += AppNames.translated(in: url)
            result.append(AppCandidate(names: unique(names), url: url, bundleID: bundle?.bundleIdentifier, isRunning: false))
        }

        func contents(_ directory: URL) -> [URL] {
            let items = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey, .isHiddenKey])
            return (items ?? []).filter { !$0.lastPathComponent.hasPrefix(".") }
        }

        for root in roots {
            for item in contents(root) {
                if item.pathExtension == "app" {
                    add(item)
                } else if let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isHiddenKey]),
                          values.isDirectory == true, values.isHidden != true {
                    contents(item).forEach(add)
                }
            }
        }
        extras.forEach(add)
        return result
    }

    private static func unique(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
