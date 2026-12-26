// OnlySkyCore — what one turn leaves in the journal.
import Foundation
import OnlySkyContract

/// The clocks of a turn. Marks are milliseconds since `speechEnd` (talk key released).
public enum TurnClock: String, Codable, CaseIterable, Sendable {
    case speechEnd, transcript, routed, firstToken, firstLine, executed, settled
}

/// One journal line.
public struct TurnRecord: Codable, Equatable, Sendable {
    public var id: UUID
    public var startedAt: Date
    public var utterance: String
    /// `Route.name`: stop, instant, element, executor, planner, background.
    public var route: String
    /// Keyed by `TurnClock.rawValue`; milliseconds since the end of speech.
    public var marks: [String: Int]
    /// Rendered DSL lines (`ActionParser.render`), in execution order. The text of a `type` into a secure
    /// field or denied by the gate is stored as `type <redacted>` (`type #N <redacted>` with an element).
    public var actions: [String]
    /// One per action: "ok", "staleTarget", "failed: …", or a gate/dry-run note.
    public var outcomes: [String]
    public var costUSD: Double
    public var error: String?

    public init(
        id: UUID = UUID(),
        startedAt: Date = Date(),
        utterance: String = "",
        route: String = "",
        marks: [String: Int] = [:],
        actions: [String] = [],
        outcomes: [String] = [],
        costUSD: Double = 0,
        error: String? = nil
    ) {
        self.id = id
        self.startedAt = startedAt
        self.utterance = utterance
        self.route = route
        self.marks = marks
        self.actions = actions
        self.outcomes = outcomes
        self.costUSD = costUSD
        self.error = error
    }
}

/// Builds a `TurnRecord` while a turn runs, timing marks on a monotonic clock.
public struct TurnRecorder: Sendable {
    public var record: TurnRecord
    /// What the turn types is the owner's own text, or made of it: no `type` of it is journaled with its text.
    public var hidesText = false
    private let speechEnd: ContinuousClock.Instant

    /// Create it when the talk key is released (`speechEnd`); set the utterance once transcribed.
    public init(utterance: String = "", startedAt: Date = Date(), speechEnd: ContinuousClock.Instant = .now) {
        self.record = TurnRecord(startedAt: startedAt, utterance: utterance)
        self.speechEnd = speechEnd
    }

    /// Records `clock` as whole milliseconds since the end of speech (never negative).
    public mutating func mark(_ clock: TurnClock, at instant: ContinuousClock.Instant = .now) {
        let elapsed = instant - speechEnd
        let milliseconds = elapsed <= .zero
            ? 0
            : Int(elapsed.components.seconds) * 1_000 + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
        record.marks[clock.rawValue] = milliseconds
    }

    /// Records an action and how it ended. Pass the element the action acted on (for `type` without an
    /// element, the focused one): the text of a `type` into a secure field is never journaled.
    public mutating func append(_ action: Action, outcome: ActionOutcome, target: UIElement? = nil) {
        switch outcome {
        case .ok: append(action, outcome: "ok", target: target)
        // Nothing was typed: like a denied one, its text is nobody's business.
        case .staleTarget:
            record.actions.append(Self.render(action, redactingText: true))
            record.outcomes.append("staleTarget")
        case .failed(let reason): append(action, outcome: "failed: \(reason)", target: target)
        }
    }

    /// For notes that are not an `ActionOutcome` ("denied: …", "dryRun", "declined"). The text of a `type`
    /// is replaced by `<redacted>` when `target` is secure or the note starts with "denied".
    public mutating func append(_ action: Action, outcome: String, target: UIElement? = nil) {
        let redact = hidesText || target.map(Self.isSecure) == true || outcome.lowercased().hasPrefix("denied")
        record.actions.append(Self.render(action, redactingText: redact))
        record.outcomes.append(outcome)
    }

    /// Records an action the safety gate denied, as outcome "denied: <reason>". The text of a denied
    /// `type` is never journaled.
    public mutating func appendDenied(_ action: Action, reason: String, target: UIElement? = nil) {
        append(action, outcome: "denied: \(reason)", target: target)
    }

    /// `type <redacted>` / `type #N <redacted>` for a redacted `type`; `ActionParser.render` otherwise.
    static func render(_ action: Action, redactingText redact: Bool) -> String {
        guard redact, case .type(let element, _) = action else { return ActionParser.render(action) }
        return element.map { "type #\($0) <redacted>" } ?? "type <redacted>"
    }

    private static func isSecure(_ element: UIElement) -> Bool {
        element.secure || ElementRoles.canonical(element.role) == "securetextfield"
    }
}
