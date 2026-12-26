// OnlySkyModels — renders an Action as its DSL line, for prompts such as the risk
// scorer's. Kept here so Models does not depend on OnlySkyCore.
import Foundation
import OnlySkyContract

enum ActionText {
    static func render(_ action: Action) -> String {
        switch action {
        case .press(let id): "press #\(id)"
        case .clickElement(let id): "click #\(id)"
        case .clickPoint(let x, let y): "click \(x) \(y)"
        case .pointerClick(let x, let y, let button, let count, let modifiers):
            (["click \(x) \(y)"] + clickOptions(button: button, count: count) + render(modifiers)).joined(separator: " ")
        case .drag(let fromX, let fromY, let toX, let toY, let modifiers):
            (["drag \(fromX) \(fromY) to \(toX) \(toY)"] + render(modifiers)).joined(separator: " ")
        case .movePointer(let x, let y): "move \(x) \(y)"
        case .type(let element, let text):
            element.map { "type #\($0) \(quoted(text))" } ?? "type \(quoted(text))"
        case .key(let chord): "key \(render(chord))"
        case .scroll(let direction, let amount, let modifiers): (["scroll \(direction.rawValue) \(amount)"] + render(modifiers)).joined(separator: " ")
        case .stroke(let points, let holdMs, let smooth, let modifiers):
            (["stroke " + points.map { "\($0.x) \($0.y)" }.joined(separator: ", ")] + (holdMs > 0 ? ["hold \(holdMs)"] : []) + (smooth ? ["smooth"] : [])
                + render(modifiers)).joined(separator: " ")
        case .holdKey(let chord, let ms): "hold \(render(chord)) \(ms)"
        case .open(let app): "open \(quoted(app))"
        case .wait(let ms): "wait \(ms)"
        case .say(let text): "say \(quoted(text))"
        case .ask(let text): "ask \(quoted(text))"
        case .escalate: "escalate"
        case .done: "done"
        }
    }

    /// Characters shown from each end of a long text in a review (the risk scorer).
    static let reviewHead = 150
    static let reviewTail = 150

    /// The DSL line for a reviewer, bounded without hiding the end: a `type` text (or any other line)
    /// longer than head + tail characters keeps its first and last characters with the total length
    /// between them. Control characters are left in: the caller makes them visible.
    static func renderForReview(_ action: Action) -> String {
        switch action {
        case .type(let element, let text):
            let shown = excerpt(text)
            return element.map { "type #\($0) \(quoted(shown))" } ?? "type \(quoted(shown))"
        default:
            return excerpt(render(action))
        }
    }

    static func excerpt(_ text: String) -> String {
        guard text.count > reviewHead + reviewTail else { return text }
        return String(text.prefix(reviewHead)) + " … [\(text.count) caratteri in tutto] … " + String(text.suffix(reviewTail))
    }

    /// `right`/`middle`, then `double`/`triple` (another count than 1–3 is shown as `count N`).
    private static func clickOptions(button: MouseButton, count: Int) -> [String] {
        var options: [String] = []
        if button != .left { options.append(button.rawValue) }
        switch count {
        case 1: break
        case 2: options.append("double")
        case 3: options.append("triple")
        default: options.append("count \(count)")
        }
        return options
    }

    /// Held modifiers as one `cmd+shift` word in the fixed order; nothing when there are none.
    private static func render(_ modifiers: Set<Modifier>) -> [String] {
        let names = Modifier.allCases.filter { modifiers.contains($0) }.map(\.rawValue)
        return names.isEmpty ? [] : [names.joined(separator: "+")]
    }

    /// Modifiers in a fixed order (cmd, shift, alt, ctrl, fn), then the key.
    private static func render(_ chord: KeyChord) -> String {
        let modifiers = Modifier.allCases.filter { chord.modifiers.contains($0) }.map(\.rawValue)
        return (modifiers + [chord.key]).joined(separator: "+")
    }

    private static func quoted(_ text: String) -> String {
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}
