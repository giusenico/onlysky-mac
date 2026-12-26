// OnlySkyModels — several displays: which one a screenshot shows, and `look_at_display` for the others.
//
// All of it only when more than one is connected: with one, the tools, the prompt and the results are the same bytes as ever.
import Foundation
import OnlySkyContract

extension PlannerPrompt {
    static let lookAtDisplayToolName = "look_at_display"

    /// `look_at_display`, offered in both modes after the others, for the whole of a run that starts with several displays.
    static let lookAtDisplayTool: JSONValue = .object([
        "name": .string(lookAtDisplayToolName),
        "description": """
        Take a screenshot of another display. Several are connected, and the screenshot action shows only the one with \
        the window in front. What this returns is then the most recent screenshot: coordinates are pixels of it. It \
        changes nothing. Each display is called by the side of the main one it is on, as written beside every \
        screenshot. Use it when what you need is not on the display you see.
        """,
        "input_schema": [
            "type": "object",
            "properties": [
                "display": ["type": "string", "description": "Its name: main, left, right, above or below; a farther one on the same side is \"left 2\"."],
            ],
            "required": ["display"],
        ],
    ])

    static func tools(for mode: PlannerMode, severalDisplays: Bool) -> [JSONValue] {
        (mode == .guide ? guideTools : tools) + (severalDisplays ? [lookAtDisplayTool] : [])
    }

    static func displayName(_ input: JSONValue?) -> String {
        guard case .object(let fields) = input ?? .null, case .string(let name) = fields["display"] else { return "" }
        return name
    }

    /// A screenshot as a tool result shows it: which display it is and which others there are, when there are, then the image.
    static func shown(_ frame: CapturedFrame) -> [PlannerBlock] {
        let image = PlannerBlock.image(base64: frame.jpeg.base64EncodedString())
        guard frame.displays.hasOthers, let shown = frame.display else { return [image] }
        var names = frame.displays.names.map { "\"\($0)\"" }
        let name = names.remove(at: shown)
        return [.text("This is the display \(name). The others: \(names.joined(separator: ", "))."), image]
    }
}
