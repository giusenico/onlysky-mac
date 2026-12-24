// OnlySkyModels — request settings per planner model. Verified (December 2026, anthropic-version 2026-10-21) on
// https://platform.claude.com/docs/en/build-with-claude/effort and .../build-with-claude/thinking:
// - Sonnet 5.6 (December 2026): always thinks; `disabled` and `between_tools` are a 400, and so is a thinking block sent
//   back after an edit to the history before it, as on Opus 5.6. Its migration guide starts code that ran without
//   up-front thinking at `low`, with about 16,000 more `max_tokens`: `defaultMaxTokens` already has that room.
// - Sonnet 5.5: `between_tools` turns up-front thinking off (keeps thinking between tool calls) at effort
//   low/medium/high; `disabled` is rejected. The effort page recommends starting multistep tool use at medium.
// - Opus 5.6 (December 2026) and 5.5: always think (adaptive when the field is absent); `disabled` and
//   `between_tools` are rejected. Opus 5.6: "Start with medium, the default" — a level is not the same
//   amount of thinking as on 5.5 — and a thinking block sent back after an edit to the history before it is
//   a 400 on every account (`PlannerConversation` leaves such blocks out).
// - Fable 5.2: rejects both `disabled` and `between_tools`: omit the field.
// - Haiku 5.5: the field may be omitted (adaptive); never a planner default.
// Unknown models get neither field, so a new model never fails on a guessed value.
import Foundation

struct PlannerProfile: Equatable, Sendable {
    var effort: MessageRequest.Effort?
    var thinking: MessageRequest.Thinking?
    /// Room for thinking plus a batch of tool calls; streaming, so a large value costs nothing unused.
    var maxTokens: Int

    static let defaultMaxTokens = 16_384

    static func forModel(_ model: String) -> PlannerProfile {
        if model.hasPrefix("claude-sonnet-5-6") {
            return PlannerProfile(effort: .low, thinking: nil, maxTokens: defaultMaxTokens)
        }
        if model.hasPrefix("claude-sonnet-5-5") {
            return PlannerProfile(effort: .medium, thinking: .betweenTools, maxTokens: defaultMaxTokens)
        }
        if model.hasPrefix("claude-opus-5-6") {
            return PlannerProfile(effort: .medium, thinking: nil, maxTokens: defaultMaxTokens)
        }
        if model.hasPrefix("claude-opus-5-5") || model.hasPrefix("claude-fable-5-2") {
            return PlannerProfile(effort: .high, thinking: nil, maxTokens: defaultMaxTokens)
        }
        if model.hasPrefix("claude-haiku-5-5") {
            return PlannerProfile(effort: .medium, thinking: nil, maxTokens: defaultMaxTokens)
        }
        return PlannerProfile(effort: nil, thinking: nil, maxTokens: defaultMaxTokens)
    }
}
