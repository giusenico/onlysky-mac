// Test doubles. None of them touches a macOS API that posts input, captures media or prompts.
import CoreGraphics
import Foundation
import OnlySkyContract
@testable import OnlySkyPlatform

// MARK: - Clock

final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: TimeInterval

    init(_ start: TimeInterval = 0) { value = start }

    var now: TimeInterval {
        lock.lock(); defer { lock.unlock() }
        return value
    }

    func advance(_ seconds: TimeInterval) {
        lock.lock(); value += seconds; lock.unlock()
    }

    func set(_ seconds: TimeInterval) {
        lock.lock(); value = seconds; lock.unlock()
    }
}

// MARK: - Accessibility tree

final class FakeAXNode: AXNode {
    var role: String
    var subrole: String?
    var title: String?
    var desc: String?
    var help: String?
    var placeholder: String?
    var value: String?
    var frame: CGRect?
    var enabled: Bool
    var focused: Bool
    var hidden: Bool
    var children: [FakeAXNode]
    var valid = true
    /// Called on every attribute read: lets a test advance a fake clock per node.
    var onRead: (() -> Void)?

    private(set) var infoReads = 0
    private(set) var valueReads = 0

    init(
        _ role: String,
        subrole: String? = nil,
        title: String? = nil,
        desc: String? = nil,
        help: String? = nil,
        placeholder: String? = nil,
        value: String? = nil,
        frame: CGRect? = nil,
        enabled: Bool = true,
        focused: Bool = false,
        hidden: Bool = false,
        children: [FakeAXNode] = []
    ) {
        self.role = role
        self.subrole = subrole
        self.title = title
        self.desc = desc
        self.help = help
        self.hidden = hidden
        self.placeholder = placeholder
        self.value = value
        self.frame = frame
        self.enabled = enabled
        self.focused = focused
        self.children = children
    }

    func readInfo() -> AXNodeInfo<FakeAXNode>? {
        infoReads += 1
        onRead?()
        guard valid else { return nil }
        return AXNodeInfo(
            role: role,
            subrole: subrole,
            title: title,
            descriptionText: desc,
            help: help,
            placeholder: placeholder,
            frame: frame,
            enabled: enabled,
            focused: focused,
            hidden: hidden,
            children: children
        )
    }

    func readValue() -> String? {
        valueReads += 1
        return value
    }

    /// What a page or a text area gives of itself in one read.
    var whole: String?
    func readWholeText(maxCharacters: Int) -> String? { whole.map { String($0.prefix(maxCharacters)) } }

    /// The attributes read one by one, and those that were asked for, in order.
    var attributes: [AXSingleAttribute: String] = [:]
    private(set) var attributeReads: [AXSingleAttribute] = []
    var onAttributeRead: (() -> Void)?
    func readAttribute(_ attribute: AXSingleAttribute) -> String? {
        attributeReads.append(attribute)
        onAttributeRead?()
        return attributes[attribute]
    }
    func with(_ attribute: AXSingleAttribute, _ value: String) -> FakeAXNode {
        attributes[attribute] = value
        return self
    }

    /// Every node of the subtree, self included.
    var subtree: [FakeAXNode] { [self] + children.flatMap(\.subtree) }
}

func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect {
    CGRect(x: x, y: y, width: w, height: h)
}

// MARK: - Action targets and environment

final class FakeTarget: ActionTarget, @unchecked Sendable {
    var observed: ObservedElement?
    var pressResult: PressResult = .ok
    var settable = true
    var focusSucceeds = true

    private(set) var pressCount = 0
    private(set) var focusCount = 0
    private(set) var setValues: [String] = []
    private(set) var observeCount = 0
    /// Called when the target is acted on through Accessibility.
    var onPress: (() -> Void)?
    var onSetValue: (() -> Void)?

    init(_ observed: ObservedElement?) { self.observed = observed }

    convenience init(from element: UIElement) {
        self.init(ObservedElement(role: element.role, label: element.label, frame: element.frame, secure: element.secure))
    }

    func observe() -> ObservedElement? { observeCount += 1; return observed }
    func press() -> PressResult { pressCount += 1; onPress?(); return pressResult }
    func focus() -> Bool { focusCount += 1; return focusSucceeds }
    func canSetValue() -> Bool { settable }
    func setValue(_ text: String) -> Bool { setValues.append(text); onSetValue?(); return true }
}

struct PostedKey: Equatable {
    let code: CGKeyCode
    let modifiers: Set<Modifier>
}

enum MouseEvent: Equatable {
    case move(CGPoint)
    case click(CGPoint)
}

/// What an action did, in order (`FakeActorEnvironment.trace`).
enum TraceEntry: Equatable {
    /// Any hit-test at a point.
    case check(CGPoint)
    case move(CGPoint)
    case pause(Int)
    /// A button going down (or a whole plain click).
    case down(CGPoint)
    case press, setValue, typed, key
    case scroll(CGPoint?)
}

struct PostedScroll: Equatable {
    let deltaX: Int
    let deltaY: Int
    let point: CGPoint?
    var modifiers: Set<Modifier> = []
}

final class FakeSound: SoundSystem, @unchecked Sendable {
    var level: Double?
    var muted = false
    var playing: Bool?
    var isInCall = false
    var canPress = true
    private(set) var pressed: [MediaKey] = []

    init(level: Double? = 0.5, playing: Bool? = true) { (self.level, self.playing) = (level, playing) }

    func volume() -> Double? { level }
    func setVolume(_ volume: Double) -> Bool {
        guard level != nil else { return false }
        level = volume
        return true
    }
    func setMuted(_ muted: Bool) -> Bool {
        guard level != nil else { return false }
        self.muted = muted
        return true
    }
    func isPlaying() -> Bool? { playing }
    func seemsInCall() -> Bool { isInCall }
    func press(_ key: MediaKey) -> Bool {
        pressed.append(key)
        return canPress
    }
}

final class FakeActorEnvironment: ActorEnvironment, @unchecked Sendable {
    let speakers = FakeSound()
    var sound: any SoundSystem { speakers }
    /// What the close button of the window in use answers; nil: it has none.
    var closeButton: PressResult? = .ok
    private(set) var closed = 0
    func closeFocusedWindow() -> PressResult? {
        closed += 1
        return closeButton
    }
    static let app = FrontmostApp(name: "Esempio", bundleID: "com.example.app", pid: 100)

    /// The live (Accessibility) frontmost app.
    var frontmost: FrontmostApp? = FakeActorEnvironment.app
    /// What `NSWorkspace` (refreshed only by the run loop) would say.
    var workspaceFrontmost: FrontmostApp? = FakeActorEnvironment.app
    /// Pid recorded with the snapshot; nil = snapshot unknown to the registry.
    var snapshotPIDValue: pid_t? = FakeActorEnvironment.app.pid
    /// What the registry knows of the snapshot.
    var retention: SnapshotRetention = .retained
    /// The element under the point and its ancestors (hit first), compared by identity with the judged
    /// row's target when `pointHit` is not set.
    var underPoint: [FakeTarget]?
    var targets: [Int: FakeTarget] = [:]
    /// Visible area recorded with each element at snapshot time.
    var clips: [Int: CGRect] = [:]
    /// What is on top at a point, relative to the target (default: the target itself).
    var hitRelation: (CGPoint) -> TargetRelation = { _ in .target }
    /// What the `click x y` hit-test finds, given the judged row's target. Default: the judged row
    /// itself (or, with no row, some element) in the live frontmost process.
    var pointHit: ((CGPoint, FakeTarget?) -> PointHit?)?
    /// What the live hit-test (`liveHit(at:)`) finds at a point.
    var liveHitAt: (CGPoint) -> LiveHit = { _ in .unavailable }
    /// What is at a drop point, in whatever app is on top there.
    var dropHitAt: (CGPoint) -> DropHit = { _ in .unavailable }
    /// Called with every pointer event posted; false = that post fails.
    var onPointer: ((PointerEvent) -> Bool)?
    /// The same for the events of a held key.
    var onKey: ((KeyEvent) -> Bool)?
    private(set) var keyEvents: [KeyEvent] = []
    private(set) var dropHitChecks: [CGPoint] = []
    private(set) var dropHitsBesides: [pid_t] = []
    /// The system double-click interval (`NSEvent.doubleClickInterval`).
    var doubleClickSeconds: TimeInterval = 0.5
    /// The focused element relative to the target (default: the target, not secure).
    var focusReport: () -> FocusReport? = { FocusReport(relation: .target, secure: false) }
    var secureInput: SecureInputState = .none
    /// The cheap system-wide probe (`IsSecureEventInputEnabled`); default: `secureInput == .secureEventInput`.
    var secureProbe: (() -> Bool)?
    var displays: [CGRect] = [rect(0, 0, 1512, 982), rect(1512, 0, 1920, 1080)]
    /// Where the real pointer is. Unknown by default, so every approach is a single move; once set it
    /// follows the moves, and approaches glide.
    var cursor: CGPoint?
    /// How late the waits of a glide wake up, in order (then on time), in seconds.
    var wakeDelays: [TimeInterval] = []
    var windowFrame: CGRect? = rect(0, 0, 800, 600)
    var layout: [Character: LayoutKey] = [:]
    /// The layout's Command layer (looked up when the chord holds cmd).
    var commandLayout: [Character: LayoutKey] = [:]
    var apps: [AppCandidate] = []
    var activationSucceeds = true
    var postingAllowed = true
    /// The table is of an app OnlySky never acts on (an excluded app, OnlySky itself).
    var refusedSnapshot = false
    /// Hooks that let a test change the world in the middle of an action.
    var onLayoutLookup: (() -> Void)?
    var onMove: (() -> Void)?
    var onScroll: (() -> Void)?
    var onType: (() -> Void)?
    /// Called at every live read of the app in front.
    var onFrontmostRead: (() -> Void)?

    /// Everything done, in order, across the separate logs below.
    private(set) var trace: [TraceEntry] = []
    func note(_ entry: TraceEntry) { trace.append(entry) }
    /// The clock glides are measured against: moved only by their own waits, and by a test.
    var clock: TimeInterval = 1000
    /// Every step of the pointer towards a target, with the position its deltas are measured from.
    private(set) var steps: [(from: CGPoint?, to: CGPoint)] = []

    private(set) var hitTests: [CGPoint] = []
    private(set) var pointChecks: [(point: CGPoint, row: FakeTarget?)] = []
    private(set) var liveHitChecks: [CGPoint] = []
    /// Every pointer event posted (attempted), in order.
    private(set) var pointer: [PointerEvent] = []
    private(set) var focusChecks = 0
    private(set) var mouse: [MouseEvent] = []
    private(set) var layoutRequests: [(Character, Set<Modifier>)] = []
    var clicks: [CGPoint] { mouse.compactMap { if case .click(let point) = $0 { point } else { nil } } }
    var moves: [CGPoint] { mouse.compactMap { if case .move(let point) = $0 { point } else { nil } } }
    private(set) var typed: [String] = []
    var typedText: String { typed.joined() }
    private(set) var keys: [PostedKey] = []
    private(set) var scrolls: [PostedScroll] = []
    private(set) var sleeps: [Int] = []
    private(set) var activated: [AppCandidate] = []

    var sideEffectCount: Int {
        mouse.count + pointer.count + typed.count + keys.count + keyEvents.count + scrolls.count + sleeps.count + activated.count
            + targets.values.reduce(0) { $0 + $1.pressCount + $1.focusCount + $1.setValues.count }
    }

    func canPostEvents() -> Bool { postingAllowed }
    var frontmostReader: FrontmostReader {
        FrontmostReader(accessibility: { [unowned self] in self.onFrontmostRead?(); return self.frontmost }, workspace: { [unowned self] in self.workspaceFrontmost })
    }
    func snapshotPID(for snapshot: UISnapshot) -> pid_t? { snapshotPIDValue }
    func snapshotRetention(_ snapshot: UISnapshot) -> SnapshotRetention { retention }
    func refusesApp(of snapshot: UISnapshot) -> Bool { refusedSnapshot }
    func target(for element: UIElement, in snapshot: UISnapshot) -> TargetLookup? {
        targets[element.id].map { TargetLookup(target: $0, clip: clips[element.id]) }
    }
    func topmostElement(at point: CGPoint, relativeTo target: ActionTarget) -> TargetRelation {
        hitTests.append(point)
        note(.check(point))
        return hitRelation(point)
    }
    func elementHit(at point: CGPoint, row: ActionTarget?) -> PointHit? {
        let row = row as? FakeTarget
        pointChecks.append((point, row))
        note(.check(point))
        if let pointHit { return pointHit(point, row) }
        guard let pid = frontmost?.pid else { return nil }
        if let underPoint {
            guard let row, let index = underPoint.firstIndex(where: { $0 === row }) else { return PointHit(pid: pid, relation: .outside) }
            let below = underPoint[..<index].map { HitElement(role: $0.observed?.role ?? "", label: $0.observed?.label ?? "", pressable: false) }
            return PointHit(pid: pid, relation: .inside(below: Array(below)))
        }
        return PointHit(pid: pid, relation: row == nil ? .outside : .inside(below: []))
    }
    func liveHit(at point: CGPoint) -> LiveHit {
        liveHitChecks.append(point)
        note(.check(point))
        return liveHitAt(point)
    }
    func dropHit(at point: CGPoint, besides front: pid_t?) -> DropHit {
        dropHitChecks.append(point)
        if let front { dropHitsBesides.append(front) }
        note(.check(point))
        return dropHitAt(point)
    }
    func focusedElement(relativeTo target: ActionTarget) -> FocusReport? {
        focusChecks += 1
        return focusReport()
    }
    func secureEventInputEnabled() -> Bool { secureProbe?() ?? (secureInput == .secureEventInput) }
    func secureInputState() -> SecureInputState { secureEventInputEnabled() ? .secureEventInput : secureInput }
    func displayBounds() -> [CGRect] { displays }
    func cursorLocation() -> CGPoint? { cursor }
    func focusedWindowFrame() -> CGRect? { windowFrame }
    func layoutKey(for character: Character, holding: Set<Modifier>) async -> LayoutKey? {
        layoutRequests.append((character, holding))
        onLayoutLookup?()
        return holding.contains(.cmd) ? commandLayout[character] : layout[character]
    }
    /// A step towards a target: in `mouse`, and in `pointer` with the gestures' own events.
    func moveMouse(to point: CGPoint, from previous: CGPoint?) async -> Bool {
        mouse.append(.move(point))
        steps.append((previous, point))
        note(.move(point))
        if cursor != nil { cursor = point }
        onMove?()
        let event = PointerEvent.move(to: point)
        pointer.append(event)
        return onPointer?(event) ?? true
    }
    func clickMouse(at point: CGPoint) async -> Bool { mouse.append(.click(point)); note(.down(point)); return true }
    func postPointer(_ event: PointerEvent) async -> Bool {
        pointer.append(event)
        if event.kind == .down { note(.down(event.location)) }
        return onPointer?(event) ?? true
    }
    func doubleClickInterval() async -> TimeInterval { doubleClickSeconds }
    func typeText(_ text: String) async -> Bool { typed.append(text); note(.typed); onType?(); return true }
    func pressKey(_ code: CGKeyCode, modifiers: Set<Modifier>) async -> Bool {
        keys.append(PostedKey(code: code, modifiers: modifiers)); note(.key); return true
    }
    func postKey(_ event: KeyEvent) async -> Bool {
        keyEvents.append(event)
        return onKey?(event) ?? true
    }
    func scroll(deltaX: Int, deltaY: Int, at point: CGPoint?, modifiers: Set<Modifier>) async -> Bool {
        scrolls.append(PostedScroll(deltaX: deltaX, deltaY: deltaY, point: point, modifiers: modifiers)); note(.scroll(point)); onScroll?(); return true
    }
    func sleep(milliseconds: Int) async -> Bool { sleeps.append(milliseconds); note(.pause(milliseconds)); return true }
    func uptime() -> TimeInterval { clock }
    func sleep(until uptime: TimeInterval) async -> Bool {
        clock = max(clock, uptime) + (wakeDelays.isEmpty ? 0 : wakeDelays.removeFirst())
        return !Task.isCancelled
    }
    func applicationCandidates() -> [AppCandidate] { apps }
    /// Runs once the app was asked to open: an app that never answers waits here.
    var onActivate: (@Sendable () async -> Void)?
    func activate(_ app: AppCandidate) async -> Bool {
        activated.append(app)
        await onActivate?()
        return activationSucceeds
    }
}

// MARK: - Screen capture

enum FakeCaptureError: Error { case unavailable }

final class FakeCapturer: ScreenCapturing, @unchecked Sendable {
    private let lock = NSLock()
    private var frames: [Data]
    private let repeatLast: Bool
    private let failing: Bool
    private(set) var requestedEdges: [Int] = []

    init(frames: [Data], repeatLast: Bool = true) {
        self.frames = frames
        self.repeatLast = repeatLast
        self.failing = false
    }

    init(failing: Bool) {
        self.frames = []
        self.repeatLast = false
        self.failing = failing
    }

    var captureCount: Int {
        lock.withLock { requestedEdges.count }
    }

    func captureFrame(maxLongEdge: Int) async throws -> CapturedFrame {
        let next: Data? = lock.withLock {
            requestedEdges.append(maxLongEdge)
            if failing { return nil }
            guard let next = frames.first else { return nil }
            if frames.count > 1 || !repeatLast { frames.removeFirst() }
            return next
        }
        guard let next else { throw FakeCaptureError.unavailable }
        return CapturedFrame(jpeg: next, pixelWidth: 64, pixelHeight: 40, pointsPerPixel: 1, takenAt: Date())
    }
}

/// A solid image with an optional dark square, encoded as JPEG in memory (never written to disk).
func makeJPEG(gray: CGFloat, square: CGRect? = nil, width: Int = 160, height: Int = 100) -> Data {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    context.setFillColor(CGColor(red: gray, green: gray, blue: gray, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    if let square {
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(square)
    }
    return JPEGEncoder.encode(context.makeImage()!, quality: 0.7)!
}
