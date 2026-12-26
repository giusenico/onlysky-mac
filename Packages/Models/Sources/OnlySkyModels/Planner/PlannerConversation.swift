// OnlySkyModels — the planner's message history and how it is rendered for each request.
//
// Screenshots are pruned in batches (computer-use docs, "Manage screenshot history": prune several at
// a time rather than one per turn, so the request prefix stays stable between prunes). Up to
// `maxScreenshots` stay in the conversation; when one more would be kept, the oldest are replaced by
// a short text placeholder, all in one step, so that `keepAfterPrune` remain.
//
// Assistant turns are stored exactly as the API returned them (every block, in order, thinking with
// its signature and redacted_thinking included) and sent back unchanged — preserved-thinking docs,
// "send each assistant turn back exactly as the API returned it". The one exception is the docs' rule
// for pruning (computer-use docs, "Drop thinking that pruning invalidates"; preserved-thinking
// prefix checks): a thinking block is checked against the history before it at the time it was
// produced, so once a screenshot before it has been replaced, its thinking and redacted_thinking
// blocks are left out. Thinking sent back must also be an unbroken run ("leave out the oldest, the
// newest, or all of them, but not one in between"): a block still valid on its own (a turn that saw no
// screenshot, such as the first) is left out too when a later one is. Between prunes nothing changes,
// so the blocks stay. Escalation never reaches this history: it starts a fresh conversation.
//
// Prompt caching (https://platform.claude.com/docs/en/build-with-claude/prompt-caching, order
// tools → system → messages): the stable prefix is cached by the planner's system block. In
// `messages`, at most three more breakpoints (four in all, the API's limit):
// - on the last block of the last message. Between prunes the next request repeats this one
//   unchanged and extends it, so it reads everything up to here back and writes one turn further;
// - on the same block of the request before. The API looks for it 20 positions back from the last
//   one, and a response of ten calls with a thinking block before each is more than that;
// - after a prune, on the last block of the message holding the newest image replaced by that prune.
//   Nothing before that point changes until the following prune, whose request reads the entry back
//   there instead of starting again from the system block: it marks that point and its own, and no
//   request before, since nothing of what was sent after that point is the same.
import Foundation
import OnlySkyContract

/// One content block of the planner conversation, before rendering.
indirect enum PlannerBlock: Equatable, Sendable {
    case text(String)
    /// A JPEG screenshot, base64.
    case image(base64: String)
    /// An assistant tool call echoed back; `toolset` is "computer" for toolset members, nil for custom tools.
    case toolUse(id: String, name: String, input: JSONValue, toolset: String?)
    /// An assistant content block exactly as the API returned it (thinking, redacted_thinking, text, tool_use, …).
    case raw(JSONValue)
    case toolResult(toolUseID: String, toolset: String?, content: [PlannerBlock], isError: Bool)
}

struct PlannerConversation: Sendable {
    /// Most screenshots ever sent in one request.
    static let maxScreenshots = 6
    /// Screenshots left after a prune.
    static let keepAfterPrune = 3
    static var prunedPlaceholder: String { tr("[screenshot precedente rimosso]", "[earlier screenshot removed]") }

    private struct Message {
        let role: MessageRequest.Role
        var content: [PlannerBlock]
        /// For an assistant message: how many images were replaced in the request that produced it.
        let prunedWhenProduced: Int
    }

    /// Fixed when the conversation starts: what was already sent must not change when the interface's language does.
    private let placeholder = Self.prunedPlaceholder
    private var messages: [Message] = []
    private var totalImages = 0
    /// The oldest `prunedImages` images are sent as the placeholder. Changes only at a prune.
    private var prunedImages = 0
    /// `prunedImages` after each prune, oldest first.
    private var prunes: [Int] = []

    var isEmpty: Bool { messages.isEmpty }

    mutating func appendUser(_ content: [PlannerBlock]) {
        append(.user, content)
    }

    mutating func appendAssistant(_ content: [PlannerBlock]) {
        append(.assistant, content)
    }

    /// Adds text blocks at the end of the last message when it is the user's (after its tool_results,
    /// where text is allowed), otherwise as a new user message. Images are never added this way.
    mutating func appendToLastUser(_ texts: [String]) {
        guard let last = messages.indices.last, messages[last].role == .user else {
            append(.user, texts.map(PlannerBlock.text))
            return
        }
        messages[last].content += texts.map(PlannerBlock.text)
    }

    private mutating func append(_ role: MessageRequest.Role, _ content: [PlannerBlock]) {
        messages.append(Message(role: role, content: content, prunedWhenProduced: prunedImages))
        totalImages += content.reduce(0) { $0 + $1.imageCount }
        if totalImages - prunedImages > Self.maxScreenshots {
            prunedImages = totalImages - Self.keepAfterPrune
            prunes.append(prunedImages)
        }
    }

    /// The messages as sent: pruned screenshots replaced, thinking they invalidate left out, cache breakpoints placed.
    func render() -> [MessageRequest.Message] {
        let thinkingCutoff = lastInvalidThinking()
        var toPrune = prunedImages
        var messageOfImage: [Int] = [] // message index of every image, in order
        var rendered: [(role: MessageRequest.Role, content: [PlannerBlock])] = []
        for (index, message) in messages.enumerated() {
            var content = message.content
            if let thinkingCutoff, index <= thinkingCutoff {
                content.removeAll(where: \.isThinking)
            }
            let images = message.content.reduce(0) { $0 + $1.imageCount }
            messageOfImage += Array(repeating: index, count: images)
            content = content.map { $0.pruningImages(&toPrune, placeholder: placeholder) }
            rendered.append((message.role, content))
        }

        // The end of the request before, unless a prune has changed what it had sent.
        let answer = messages.lastIndex { $0.role == .assistant }
        let previousEnd = answer.flatMap { $0 > 0 && messages[$0].prunedWhenProduced == prunedImages ? $0 - 1 : nil }
        var breakpoints = Set(prunes.suffix(previousEnd == nil ? 2 : 1).map { messageOfImage[$0 - 1] })
        breakpoints.formUnion([previousEnd, rendered.indices.last].compactMap(\.self))
        return rendered.enumerated().map { index, message in
            let lastBlock = message.content.count - 1
            let content = message.content.enumerated().map { blockIndex, block in
                MessageRequest.ContentBlock.raw(block.json(cacheBreakpoint: breakpoints.contains(index) && blockIndex == lastBlock))
            }
            return MessageRequest.Message(role: message.role, content: content)
        }
    }

    /// Index of the newest assistant message whose thinking the current pruning invalidates. Thinking
    /// is left out up to and including it, so what is sent is the newest unbroken run.
    private func lastInvalidThinking() -> Int? {
        var imagesBefore = 0
        var cutoff: Int?
        for (index, message) in messages.enumerated() {
            if message.role == .assistant, message.content.contains(where: \.isThinking),
               !Self.historyUnchanged(imagesBefore: imagesBefore, prunedNow: prunedImages, prunedThen: message.prunedWhenProduced) {
                cutoff = index
            }
            imagesBefore += message.content.reduce(0) { $0 + $1.imageCount }
        }
        return cutoff
    }

    /// Whether the history before an assistant message is what it was when that message was produced.
    /// The request that produced it had replaced `prunedThen` images, all of them before the message;
    /// now the oldest `prunedNow` images of the conversation are replaced, `min(prunedNow, imagesBefore)`
    /// of them before it. Equal counts mean nothing before it has changed.
    static func historyUnchanged(imagesBefore: Int, prunedNow: Int, prunedThen: Int) -> Bool {
        min(prunedNow, imagesBefore) == prunedThen
    }
}

extension PlannerBlock {
    var imageCount: Int {
        switch self {
        case .image: 1
        case .toolResult(_, _, let content, _): content.reduce(0) { $0 + $1.imageCount }
        case .text, .toolUse, .raw: 0
        }
    }

    /// A tool_result with `is_error: true`.
    var isErrorResult: Bool {
        guard case .toolResult(_, _, _, let isError) = self else { return false }
        return isError
    }

    /// A `thinking` or `redacted_thinking` block returned by the API.
    var isThinking: Bool {
        guard case .raw(let value) = self, let type = value["type"]?.stringValue else { return false }
        return type == "thinking" || type == "redacted_thinking"
    }

    /// Replaces the first `remaining` images (in order) with `placeholder`.
    func pruningImages(_ remaining: inout Int, placeholder: String) -> PlannerBlock {
        switch self {
        case .image where remaining > 0:
            remaining -= 1
            return .text(placeholder)
        case .toolResult(let id, let toolset, let content, let isError) where remaining > 0:
            return .toolResult(toolUseID: id, toolset: toolset, content: content.map { $0.pruningImages(&remaining, placeholder: placeholder) }, isError: isError)
        default:
            return self
        }
    }

    func json(cacheBreakpoint: Bool = false) -> JSONValue {
        var object: [String: JSONValue]
        switch self {
        case .raw(let value):
            // Thinking blocks cannot carry cache_control (prompt-caching docs); breakpoints are only ever
            // placed in user messages, so this guard is a safety net.
            guard cacheBreakpoint, !isThinking, case .object(let fields) = value else { return value }
            object = fields
        case .text(let text):
            object = ["type": "text", "text": .string(text)]
        case .image(let base64):
            object = ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": .string(base64)]]
        case .toolUse(let id, let name, let input, let toolset):
            object = ["type": "tool_use", "id": .string(id), "name": .string(name), "input": input]
            if let toolset { object["toolset_name"] = .string(toolset) }
        case .toolResult(let id, let toolset, let content, let isError):
            object = ["type": "tool_result", "tool_use_id": .string(id), "content": .array(content.map { $0.json() })]
            if let toolset { object["toolset_name"] = .string(toolset) }
            if isError { object["is_error"] = true }
        }
        if cacheBreakpoint { object["cache_control"] = ["type": "ephemeral"] }
        return .object(object)
    }
}
