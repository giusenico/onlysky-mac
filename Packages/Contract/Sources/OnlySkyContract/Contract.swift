// OnlySkyContract — shared types. Every module depends on them.
// Imports Foundation only (CGRect comes from Foundation on macOS).
import Foundation

// MARK: - Screen model

/// One row of the numbered element table of the frontmost app.
public struct UIElement: Equatable, Sendable, Codable {
    public let id: Int
    public let role: String
    public let label: String
    public let value: String?
    /// Screen points, origin at the top-left of the main display.
    public let frame: CGRect
    public let enabled: Bool
    public let focused: Bool
    /// `AXSecureTextField`: its value is never read.
    public let secure: Bool

    public init(
        id: Int,
        role: String,
        label: String,
        value: String?,
        frame: CGRect,
        enabled: Bool,
        focused: Bool,
        secure: Bool
    ) {
        self.id = id
        self.role = role
        self.label = label
        self.value = value
        self.frame = frame
        self.enabled = enabled
        self.focused = focused
        self.secure = secure
    }
}

// With Foundation alone, CGRect is the bare C struct: its Equatable/Codable conformances live in the
// CoreGraphics overlay. So UIElement spells them out instead of adding a retroactive conformance to
// CGRect, which would clash with CoreGraphics in modules that import both. The frame is encoded in
// CoreGraphics' own wire format, `[[x, y], [width, height]]`.
extension UIElement {
    public static func == (lhs: UIElement, rhs: UIElement) -> Bool {
        lhs.id == rhs.id
            && lhs.role == rhs.role
            && lhs.label == rhs.label
            && lhs.value == rhs.value
            && lhs.frame.origin.x == rhs.frame.origin.x
            && lhs.frame.origin.y == rhs.frame.origin.y
            && lhs.frame.size.width == rhs.frame.size.width
            && lhs.frame.size.height == rhs.frame.size.height
            && lhs.enabled == rhs.enabled
            && lhs.focused == rhs.focused
            && lhs.secure == rhs.secure
    }

    private enum CodingKeys: String, CodingKey {
        case id, role, label, value, frame, enabled, focused, secure
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var frame = try container.nestedUnkeyedContainer(forKey: .frame)
        var origin = try frame.nestedUnkeyedContainer()
        let x = try origin.decode(Double.self)
        let y = try origin.decode(Double.self)
        var size = try frame.nestedUnkeyedContainer()
        let width = try size.decode(Double.self)
        let height = try size.decode(Double.self)
        self.init(
            id: try container.decode(Int.self, forKey: .id),
            role: try container.decode(String.self, forKey: .role),
            label: try container.decode(String.self, forKey: .label),
            value: try container.decodeIfPresent(String.self, forKey: .value),
            frame: CGRect(origin: CGPoint(x: x, y: y), size: CGSize(width: width, height: height)),
            enabled: try container.decode(Bool.self, forKey: .enabled),
            focused: try container.decode(Bool.self, forKey: .focused),
            secure: try container.decode(Bool.self, forKey: .secure)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(role, forKey: .role)
        try container.encode(label, forKey: .label)
        try container.encodeIfPresent(value, forKey: .value)
        var frameContainer = container.nestedUnkeyedContainer(forKey: .frame)
        var origin = frameContainer.nestedUnkeyedContainer()
        try origin.encode(Double(frame.origin.x))
        try origin.encode(Double(frame.origin.y))
        var size = frameContainer.nestedUnkeyedContainer()
        try size.encode(Double(frame.size.width))
        try size.encode(Double(frame.size.height))
        try container.encode(enabled, forKey: .enabled)
        try container.encode(focused, forKey: .focused)
        try container.encode(secure, forKey: .secure)
    }
}

/// The element table of the frontmost app, rebuilt every turn (at most 150 rows).
public struct UISnapshot: Equatable, Sendable {
    public let appName: String
    public let bundleID: String
    public let windowTitle: String?
    public let elements: [UIElement]
    public let takenAt: Date
    /// The host of the page the window shows («web.whatsapp.com»), as the browser itself gives it: no text of the page can change it.
    public let pageHost: String?
    /// The system's window that picks a file to open is in front (never the one that saves).
    public let choosesFile: Bool

    public init(
        appName: String, bundleID: String, windowTitle: String?, elements: [UIElement], takenAt: Date,
        pageHost: String? = nil, choosesFile: Bool = false
    ) {
        self.appName = appName
        self.bundleID = bundleID
        self.windowTitle = windowTitle
        self.elements = elements
        self.takenAt = takenAt
        self.pageHost = pageHost
        self.choosesFile = choosesFile
    }

    /// The element whose `id` equals `id`, or `nil` if the table has none.
    public func element(_ id: Int) -> UIElement? {
        elements.first { $0.id == id }
    }
}

// MARK: - Actions

public enum Modifier: String, CaseIterable, Sendable, Codable {
    case cmd, shift, alt, ctrl, fn
}

public struct KeyChord: Equatable, Sendable {
    public let modifiers: Set<Modifier>
    public let key: String

    public init(modifiers: Set<Modifier>, key: String) {
        self.modifiers = modifiers
        self.key = key
    }
}

public enum ScrollDirection: String, Sendable {
    case up, down, left, right
}

/// The button of a `pointerClick`.
public enum MouseButton: String, Sendable, Codable {
    case left, right, middle
}

/// One line of the action DSL, parsed.
public enum Action: Equatable, Sendable {
    /// `press #N` — accessibility press on element N.
    case press(Int)
    /// `click #N` — click at the centre of element N.
    case clickElement(Int)
    /// `click X Y` — click at screen coordinates (vision planner only).
    case clickPoint(x: Int, y: Int)
    /// `click X Y [right|middle] [double|triple] [cmd+shift]` — a pointer click at screen coordinates
    /// (vision planner only). `count` 1–3; `modifiers` held for this click only. The plain left single
    /// click stays `clickPoint`.
    case pointerClick(x: Int, y: Int, button: MouseButton, count: Int, modifiers: Set<Modifier>)
    /// `drag X1 Y1 to X2 Y2 [mods]` — left button: press at the start, move, release at the end
    /// (vision planner only).
    case drag(fromX: Int, fromY: Int, toX: Int, toY: Int, modifiers: Set<Modifier>)
    /// `stroke X Y, X Y… [hold MS] [smooth] [mods]` — left button: press at the first point, keep it there for
    /// `holdMs`, follow the path (`smooth`: as a curve through the points), release at the last (vision planner
    /// only). One point: press and hold. The bounds are `GestureLimits`.
    case stroke(points: [StrokePoint], holdMs: Int, smooth: Bool, modifiers: Set<Modifier>)
    /// `move X Y` — move the pointer without clicking (hover: menus, tooltips; vision planner only).
    case movePointer(x: Int, y: Int)
    /// `type #N "text"` (element set) or `type "text"` (focused field, element nil).
    case type(element: Int?, text: String)
    /// `key cmd+s`
    case key(KeyChord)
    /// `hold right 800` — a key kept down for that many milliseconds, then released (vision planner only).
    case holdKey(KeyChord, ms: Int)
    /// `scroll down 3 [mods]` — n notches, `modifiers` held for them only (in many apps ⌘ or ⌃ zooms).
    case scroll(ScrollDirection, amount: Int, modifiers: Set<Modifier> = [])
    /// `open "Safari"` — launch or bring to front.
    case open(app: String)
    /// `wait 300` — milliseconds.
    case wait(ms: Int)
    /// `say "text"` — speak to the user.
    case say(String)
    /// `ask "question"` — ask the user and end the turn.
    case ask(String)
    /// `escalate` — the vision planner is needed.
    case escalate
    /// `done`
    case done
}

/// A point of a `stroke`, in the screen points `click X Y` uses.
public struct StrokePoint: Equatable, Sendable {
    public let x: Int
    public let y: Int

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }
}

/// How far one gesture may go: nothing stays pressed for longer.
public enum GestureLimits {
    public static let maxStrokePoints = 100
    /// Before a stroke moves, or for the whole of a press and hold.
    public static let maxPressHoldMs = 3_000
    public static let maxKeyHoldMs = 5_000
}

/// Installation default is `dryRun`.
public enum ExecutionMode: String, Sendable, Codable {
    case dryRun, act
}

public enum ActionOutcome: Equatable, Sendable {
    case ok
    /// The target changed between reading and acting; the caller replans once.
    case staleTarget
    case failed(String)
}

// MARK: - Media and input

/// A picture of a display, or of part of one. A pixel of it is the global point `origin + pixel * pointsPerPixel`.
public struct CapturedFrame: Sendable {
    public let jpeg: Data
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let pointsPerPixel: Double
    public let takenAt: Date
    /// Where its top-left corner lies, in global points (negative on a display left of or above the main one).
    public let origin: CGPoint
    /// The displays connected when it was taken; empty when not known.
    public let displays: DisplayLayout

    public init(
        jpeg: Data, pixelWidth: Int, pixelHeight: Int, pointsPerPixel: Double, takenAt: Date,
        origin: CGPoint = CGPoint(), displays: DisplayLayout = DisplayLayout()
    ) {
        self.jpeg = jpeg
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.pointsPerPixel = pointsPerPixel
        self.takenAt = takenAt
        self.origin = origin
        self.displays = displays
    }
}

public struct Transcript: Equatable, Sendable {
    public let text: String
    /// Detected language code ("it", "en"), when known.
    public let language: String?
    public let isFinal: Bool

    public init(text: String, language: String?, isFinal: Bool) {
        self.text = text
        self.language = language
        self.isFinal = isFinal
    }
}

public enum InputEvent: Equatable, Sendable {
    case talkDown, talkUp, doubleEscape, userActivity
    /// A non-modifier key went down while the talk key was held: this hold is typing, not talking
    /// (for example a right-Option chord on the Italian layout). No `talkUp` will follow for it.
    case talkCancelled
    /// A physical Escape key-down (not an auto-repeat, never one of OnlySky's own synthetic events). Every
    /// such press is reported, before `doubleEscape` when the same press completes a double Escape.
    case escapePressed
    /// The owner is writing: the second key in a row that writes went down, or a later one. One key alone is only `userActivity`.
    case typing
}

// MARK: - Safety gate

public struct GateContext: Equatable, Sendable {
    public let utterance: String
    public let appName: String
    public let bundleID: String
    /// Labels of the snapshot elements that contain the click point or are ancestor rows of the target,
    /// excluding the target itself (the safety gate judges a click through them too).
    public let containerLabels: [String]
    /// Static-text rows of the frontmost window, already capped by the session and ordered nearest first to
    /// the target or focused element (the safety gate reads all of them for generic affirmative buttons, and
    /// only the nearest ones for activation keys).
    public let windowTexts: [String]
    /// The text this turn has already typed into the currently focused element since the last non-typing
    /// action (earlier `type` texts and single printable-character `key` presses, concatenated), supplied
    /// by the session. The safety gate judges typed addresses on it, so an address typed in pieces, or key
    /// by key and then submitted with Return, is judged whole.
    public let typedRun: String
    /// The owner said something else for this task after `utterance`: a correction, an addition. The gate then grants
    /// nothing on the strength of `utterance` alone.
    public let hasLaterWords: Bool
    /// This turn wrote a text in this app, not in a search field, and nothing the owner approved has sent it since.
    public let holdsDraft: Bool
    /// Every name the app goes by, in the owner's language and in its own («Scacchi», «Chess»); `appName` need not be among them.
    public let appNames: [String]
    /// See `UISnapshot.pageHost`.
    public let pageHost: String?
    /// See `UISnapshot.choosesFile`.
    public let choosesFile: Bool
    /// This turn's last action selected everything there is.
    public let selectsAll: Bool
    /// See `UISnapshot.windowTitle`: in System Settings, the name of the pane.
    public let windowTitle: String?

    public init(
        utterance: String,
        appName: String,
        bundleID: String,
        containerLabels: [String] = [],
        windowTexts: [String] = [],
        typedRun: String = "",
        hasLaterWords: Bool = false,
        holdsDraft: Bool = false,
        appNames: [String] = [],
        pageHost: String? = nil,
        choosesFile: Bool = false,
        selectsAll: Bool = false,
        windowTitle: String? = nil
    ) {
        self.utterance = utterance
        self.appName = appName
        self.bundleID = bundleID
        self.containerLabels = containerLabels
        self.windowTexts = windowTexts
        self.typedRun = typedRun
        self.hasLaterWords = hasLaterWords
        self.holdsDraft = holdsDraft
        self.appNames = appNames
        self.pageHost = pageHost
        self.choosesFile = choosesFile
        self.selectsAll = selectsAll
        self.windowTitle = windowTitle
    }
}

/// How much of what an approved send would send could be read.
public enum SentTextRead: Equatable, Sendable {
    /// All of it: in `sentText`, or in the words of the request.
    case whole
    /// Only how it begins.
    case beginning
    /// No text was found, or none that can be read.
    case nothing
}

public struct ConfirmationRequest: Equatable, Sendable {
    public let action: Action
    public let targetLabel: String?
    public let appName: String
    public let reason: String
    /// Where the action is about to land, in screen points (origin at the top-left of the main display),
    /// for the approval panel to show; nil when no frame is known.
    public let targetFrame: CGRect?
    /// The target's Accessibility role ("AXButton"…), for the panel to name a control that has no label; nil
    /// when no target is known.
    public let targetRole: String?
    /// What an approved send would send, when the words of the request do not say it: shown whole, like a typed text.
    public let sentText: String?
    /// Nil: the yes covers no send.
    public let sentRead: SentTextRead?
    /// What the safety checks would ask of the same click, when the words of the request do not say it: one panel says both.
    public let gateReason: String?

    public init(
        action: Action, targetLabel: String?, appName: String, reason: String, targetFrame: CGRect? = nil,
        targetRole: String? = nil, sentText: String? = nil, sentRead: SentTextRead? = nil, gateReason: String? = nil
    ) {
        self.action = action
        self.targetLabel = targetLabel
        self.appName = appName
        self.reason = reason
        self.targetFrame = targetFrame
        self.targetRole = targetRole
        self.sentText = sentText
        self.sentRead = sentRead
        self.gateReason = gateReason
    }
}

// Spelled out for the same reason as `UIElement`'s: CGRect has no Equatable conformance with Foundation alone.
extension ConfirmationRequest {
    public static func == (lhs: ConfirmationRequest, rhs: ConfirmationRequest) -> Bool {
        guard lhs.action == rhs.action, lhs.targetLabel == rhs.targetLabel, lhs.appName == rhs.appName,
              lhs.reason == rhs.reason, lhs.targetRole == rhs.targetRole, lhs.sentText == rhs.sentText, lhs.sentRead == rhs.sentRead,
              lhs.gateReason == rhs.gateReason else { return false }
        switch (lhs.targetFrame, rhs.targetFrame) {
        case (nil, nil):
            return true
        case (let left?, let right?):
            return left.origin.x == right.origin.x && left.origin.y == right.origin.y
                && left.size.width == right.size.width && left.size.height == right.size.height
        default:
            return false
        }
    }
}

// MARK: - Models

public struct ExecutorTurn: Sendable {
    public let utterance: String
    public let snapshot: UISnapshot
    public let recentActions: [String]
    /// The owner's lasting preferences («usa Outlook per la posta»), one per line.
    public let preferences: [String]

    public init(utterance: String, snapshot: UISnapshot, recentActions: [String], preferences: [String] = []) {
        self.utterance = utterance
        self.snapshot = snapshot
        self.recentActions = recentActions
        self.preferences = preferences
    }
}

public struct Usage: Equatable, Sendable {
    public let model: String
    public let inputTokens: Int
    public let cacheReadTokens: Int
    /// All that was written to the prompt cache.
    public let cacheWriteTokens: Int
    /// How many of those were written to last an hour instead of 5 minutes: they cost more.
    public let cacheWriteHourTokens: Int
    public let outputTokens: Int

    public init(
        model: String, inputTokens: Int, cacheReadTokens: Int, cacheWriteTokens: Int, cacheWriteHourTokens: Int = 0, outputTokens: Int
    ) {
        self.model = model
        self.inputTokens = inputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.cacheWriteHourTokens = cacheWriteHourTokens
        self.outputTokens = outputTokens
    }
}
