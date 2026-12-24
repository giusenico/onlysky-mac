// OnlySkyModels — the fast executor (level 4): spoken request + element table → DSL lines,
// each yielded as soon as its newline arrives so Kit can act on it while the model keeps writing.
import Foundation
import OnlySkyContract

public struct HaikuExecutor: ActionLineStreaming {
    static let maxTokens = 300

    private let client: ClaudeClient
    private let model: String

    public init(client: ClaudeClient, model: String = "claude-haiku-5-5") {
        self.client = client
        self.model = model
    }

    /// Stop reasons after which the answer is complete, so an unterminated last line is whole.
    static let completeStopReasons: Set<String> = ["end_turn", "stop_sequence"]

    /// Complete lines, trimmed, blank lines dropped, each as soon as its newline arrives.
    /// - The unterminated last line is yielded only if the answer ended normally (`end_turn`,
    ///   `stop_sequence`). After any other stop (`max_tokens`, `refusal`, none) it may be cut off —
    ///   `press #12` arriving as `press #1` — so it is dropped and the stream throws `malformedStream`.
    /// - After a `done` line nothing more is yielded (the response is still drained in the background,
    ///   so its usage is recorded).
    public func lines(for turn: ExecutorTurn) -> AsyncThrowingStream<String, Error> {
        let events = client.stream(request(for: turn))
        return AsyncThrowingStream { continuation in
            let task = Task {
                var splitter = LineSplitter()
                var open = true
                var stopReason: String?
                do {
                    for try await event in events {
                        guard open else { continue }
                        switch event {
                        case .textDelta(let text):
                            for line in splitter.feed(text) {
                                continuation.yield(line)
                                if line == "done" {
                                    open = false
                                    continuation.finish()
                                    break
                                }
                            }
                        case .stop(let reason):
                            stopReason = reason
                        case .toolUse, .usage:
                            break
                        }
                    }
                    if open {
                        guard let stopReason, Self.completeStopReasons.contains(stopReason) else {
                            throw ClaudeError.malformedStream
                        }
                        if let last = splitter.finish() { continuation.yield(last) }
                        continuation.finish()
                    }
                } catch {
                    if open { continuation.finish(throwing: error) }
                }
            }
            continuation.onTermination = { reason in
                if case .cancelled = reason { task.cancel() }
            }
        }
    }

    func request(for turn: ExecutorTurn) -> MessageRequest {
        let profile = LatencyProfile.lowest(for: model)
        return MessageRequest(
            model: model,
            maxTokens: Self.maxTokens,
            system: [.init(PromptBuilder.executorSystem(), cacheBreakpoint: true)],
            messages: [.user(PromptBuilder.executorUser(turn))],
            effort: profile.effort,
            thinking: profile.thinking
        )
    }
}

/// Splits streamed text into complete lines.
struct LineSplitter {
    private var pending = ""

    /// Complete lines found so far (a line ends at any newline, CRLF included), trimmed, blanks dropped.
    mutating func feed(_ text: String) -> [String] {
        pending += text
        var lines: [String] = []
        while let newline = pending.firstIndex(where: \.isNewline) {
            let line = pending[..<newline].trimmingCharacters(in: .whitespacesAndNewlines)
            pending = String(pending[pending.index(after: newline)...])
            if !line.isEmpty { lines.append(line) }
        }
        return lines
    }

    /// The unterminated rest, if it is not blank.
    mutating func finish() -> String? {
        let line = pending.trimmingCharacters(in: .whitespacesAndNewlines)
        pending = ""
        return line.isEmpty ? nil : line
    }
}
