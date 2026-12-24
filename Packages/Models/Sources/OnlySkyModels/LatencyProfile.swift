// OnlySkyModels — the lowest-latency reasoning settings each model accepts.
// Verified on https://platform.claude.com/docs/en/build-with-claude/effort and
// .../api/errors#thinking-cannot-be-disabled (December 2026):
// - Haiku 5.5: effort `low` is the fastest level; `thinking: disabled` is accepted at effort `high` or below.
// - Sonnet 5.5: `disabled` is a 400; `between_tools` turns up-front thinking off at effort `high` or below.
// - Opus 5.6 and 5.5, Sonnet 5.6, Fable 5.2: thinking is always on (any explicit non-adaptive value is a 400); only effort lowers it.
import Foundation

struct LatencyProfile: Equatable, Sendable {
    let effort: MessageRequest.Effort?
    let thinking: MessageRequest.Thinking?

    /// True when the model answers without thinking first, so a tiny `max_tokens` is enough.
    var answersWithoutThinking: Bool {
        thinking == .disabled || thinking == .betweenTools
    }

    static func lowest(for model: String) -> LatencyProfile {
        switch model {
        case "claude-haiku-5-5": LatencyProfile(effort: .low, thinking: .disabled)
        case "claude-sonnet-5-5": LatencyProfile(effort: .low, thinking: .betweenTools)
        default: LatencyProfile(effort: .low, thinking: nil) // Opus, Sonnet 5.6, Fable and unknown models
        }
    }
}
