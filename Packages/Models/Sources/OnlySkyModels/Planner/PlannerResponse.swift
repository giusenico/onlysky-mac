// OnlySkyModels — one streamed planner response, collected: the assistant turn verbatim, its tool
// calls (each also handed over as soon as it is complete), text and stop reason. Usage is not handled
// here: the client reports every response itself.
import Foundation
import OnlySkyContract

struct PlannerToolCall: Equatable, Sendable {
    let id: String
    let name: String
    /// `toolset_name` of the tool_use block, as the API sent it: "computer" for computer-use toolset
    /// members, nil for a custom tool such as `ask_user`. Echoed in the tool_result.
    let toolset: String?
    /// The parsed input, or nil when it was not a JSON object.
    let input: JSONValue?

    var isComputerAction: Bool { toolset == PlannerPrompt.toolsetName }
    /// One the host can get ready for while its input is written: it acts on the screen, and its input is short (a long one is
    /// written for longer than what is read of the screen meanwhile is good for).
    static func isShortAction(_ name: String, toolset: String?) -> Bool { toolset == PlannerPrompt.toolsetName && shortActions.contains(name) }
    private static let shortActions: Set<String> = [
        "left_click", "right_click", "middle_click", "double_click", "triple_click", "left_click_drag", "mouse_move", "key", "hold_key", "scroll",
    ]
    /// It only looks or lets time pass.
    var isWaitOrScreenshot: Bool { isComputerAction && (name == "wait" || name == "screenshot") }
    var isAskUser: Bool { toolset == nil && name == PlannerPrompt.askToolName }
    var isOpenApp: Bool { toolset == nil && name == PlannerPrompt.openAppToolName }
    var isConfirmation: Bool { toolset == nil && name == PlannerPrompt.confirmToolName }
    var isTellUser: Bool { toolset == nil && name == PlannerPrompt.tellToolName }
    var isReadText: Bool { toolset == nil && name == PlannerPrompt.readTextToolName }
    var isLookAtDisplay: Bool { toolset == nil && name == PlannerPrompt.lookAtDisplayToolName }
    var isPointAt: Bool { toolset == nil && name == PlannerPrompt.pointToolName }
    var isWaitForUser: Bool { toolset == nil && name == PlannerPrompt.waitForUserToolName }
    var isPath: Bool { toolset == nil && name == PlannerPrompt.pathToolName }
    var isSetAlert: Bool { toolset == nil && name == PlannerPrompt.alertToolName }
    var isDraw: Bool { toolset == nil && name == PlannerPrompt.drawToolName }
}

struct PlannerResponse: Sendable {
    /// The assistant turn exactly as the API returned it: every content block, in order.
    private(set) var blocks: [JSONValue] = []
    private(set) var toolCalls: [PlannerToolCall] = []
    private(set) var text = ""
    private(set) var stopReason = "unknown"

    /// Reads the whole stream. A tool call is identified by its tool_use block's own fields. Each text
    /// delta also goes to `onText` as it arrives: control and format characters replaced by spaces, at
    /// most `maxForwarded` characters in all. Each tool call goes to `onCall` once it is complete, its input parsed
    /// (never from a response that was dropped); `onStart` hears that one that acts on the screen is being written (`isShortAction`).
    ///
    /// `use` is asked when the first tool call or text block is complete, and when the stream ends: false means
    /// the response was dropped meanwhile. Then, and when the task is cancelled before the response has ended, it
    /// throws `CancellationError`: a response is returned whole or not at all.
    static func collect(
        _ stream: AsyncThrowingStream<ResponseStreamEvent, Error>,
        maxForwarded: Int = PlannerMessages.defaultMaxReplyLength,
        use: () -> Bool = { true },
        onCall: (PlannerToolCall) -> Void = { _ in },
        onStart: () async -> Void = {},
        onText: (String) async -> Void = { _ in }
    ) async throws -> PlannerResponse {
        var response = PlannerResponse()
        var inputs: [String: String] = [:]
        var forwarded = 0
        var ended = false
        for try await event in stream {
            // What had already arrived when the task was cancelled is not read (a cancelled stream still gives it).
            try Task.checkCancellation()
            switch event {
            case .event(.textDelta(let delta)):
                response.text += delta
                let remaining = maxForwarded - forwarded
                if remaining > 0 {
                    let piece = String(ScreenText.flatten(delta).prefix(remaining))
                    forwarded += piece.count
                    if !piece.isEmpty { await onText(piece) }
                }
            case .callStarted(let name, let toolset):
                if PlannerToolCall.isShortAction(name, toolset: toolset) { await onStart() }
            case .event(.toolUse(let id, _, let inputJSON)):
                inputs[id] = inputJSON
            case .event(.usage):
                break // Reported by the client, the only source of usage.
            case .event(.stop(let reason)):
                response.stopReason = reason
                ended = true
            case .contentBlock(let block):
                response.blocks.append(block)
                if let type = block["type"]?.stringValue, type == "text" || type == "tool_use", !use() { throw CancellationError() }
                guard block["type"]?.stringValue == "tool_use",
                      let id = block["id"]?.stringValue, let name = block["name"]?.stringValue else { continue }
                // The input as streamed: text that does not parse to an object stays nil (an error result).
                let input = inputs[id].map(parseObject) ?? objectOrNil(block["input"])
                let call = PlannerToolCall(id: id, name: name, toolset: block["toolset_name"]?.stringValue, input: input)
                response.toolCalls.append(call)
                onCall(call)
            }
        }
        if !ended { try Task.checkCancellation() }
        guard use() else { throw CancellationError() }
        return response
    }

    private static func parseObject(_ json: String) -> JSONValue? {
        objectOrNil(try? JSONDecoder().decode(JSONValue.self, from: Data(json.utf8)))
    }

    private static func objectOrNil(_ value: JSONValue?) -> JSONValue? {
        guard let value, case .object = value else { return nil }
        return value
    }
}
