// OnlySkyModels — `mouse_path`: the left button goes down once, follows a path, comes up. With one point and a hold it presses and
// holds. One call is the whole gesture, judged and made as one action: the toolset's own way (button down, moves, button up, each a
// call) could leave the button pressed between two responses, and would show the gate half a gesture at a time.
import Foundation
import OnlySkyContract

extension PlannerPrompt {
    static let pathToolName = "mouse_path"

    /// `mouse_path`, offered where the model acts.
    static let pathTool: JSONValue = .object([
        "name": .string(pathToolName),
        "description": """
        Hold the left mouse button down along a path, then release it: a freehand line, a curve or a closed shape drawn in an app, \
        a signature, a selection that goes around something. With one point and hold it presses and holds there (an icon in iPhone \
        Mirroring, a button that shows more when held). One call is the whole gesture, one stroke of a drawing: put all its strokes in \
        one response. For a straight drag use left_click_drag.
        """,
        "input_schema": [
            "type": "object",
            "properties": [
                "points": [
                    "type": "array",
                    "minItems": 1,
                    "maxItems": .integer(GestureLimits.maxStrokePoints),
                    "items": ["type": "array", "items": ["type": "integer"], "minItems": 2, "maxItems": 2],
                    "description": """
                    [x, y] pixels of the latest screenshot, in order: pressed at the first, released at the last. The pointer goes straight \
                    from one to the next. A closed shape ends where it began.
                    """,
                ],
                "smooth": [
                    "type": "boolean",
                    "description": "Optional: true draws a smooth curve through the points. 8 points around it make a circle.",
                ],
                "hold": [
                    "type": "number",
                    "description": "Optional: seconds the button stays down on the first point before moving, at most 3. Needed with one point.",
                ],
                "text": [
                    "type": "string",
                    "description": "Optional: modifier keys held all along, as in shift or alt+cmd.",
                ],
            ],
            "required": ["points"],
        ],
    ])
}

extension ComputerUseMapping {
    /// What a call that acts through the toolset or `mouse_path` becomes.
    static func call(_ call: PlannerToolCall, input: JSONValue, geometry: Geometry) throws -> Call {
        try call.isPath ? path(input, geometry: geometry) : self.call(member: call.name, input: input, geometry: geometry)
    }

    /// One stroke, or press and hold. All of its points are inside the screenshot or none is used, and along its way it is as long as a
    /// drag has to be (`drag`): the ends may well be the same point.
    static func path(_ input: JSONValue, geometry: Geometry) throws -> Call {
        let invalid = ComputerUseMappingError.invalidInput(PlannerPrompt.pathToolName)
        guard case .object(let fields) = input, case .array(let given)? = fields["points"], !given.isEmpty else { throw invalid }
        guard given.count <= GestureLimits.maxStrokePoints else { throw ComputerUseMappingError.tooManyPoints(max: GestureLimits.maxStrokePoints) }
        let pixels = given.compactMap { pixels($0) }
        guard pixels.count == given.count else { throw invalid }
        var hold = 0.0
        if let value = fields["hold"], value != .null {
            guard let seconds = number(value), seconds >= 0 else { throw invalid }
            hold = seconds
        }
        var smooth = false
        if let value = fields["smooth"], value != .null {
            guard case .bool(let given) = value else { throw invalid }
            smooth = given
        }
        let modifiers = try modifiers(fields, member: PlannerPrompt.pathToolName)
        let points = try pixels.map { try screenPoint(x: $0.x, y: $0.y, in: geometry) }
        func length(_ path: [(x: Double, y: Double)]) -> Double { zip(path, path.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } }
        guard points.count == 1 ? hold > 0
            : length(pixels) >= Double(minDragPixels) && length(points.map { (Double($0.x), Double($0.y)) }) >= Double(minDragPoints) else {
            throw ComputerUseMappingError.pathTooShort(minPixels: minDragPixels)
        }
        let longest = GestureLimits.maxPressHoldMs
        let cut = hold * 1000 > Double(longest)
        return .actions(
            [.stroke(points: points.map { StrokePoint(x: $0.x, y: $0.y) }, holdMs: cut ? longest : Int((hold * 1000).rounded()), smooth: smooth, modifiers: modifiers)],
            note: cut ? tr("Pressione limitata a \(longest / 1000) secondi.", "Hold limited to \(longest / 1000) seconds.") : nil
        )
    }
}
