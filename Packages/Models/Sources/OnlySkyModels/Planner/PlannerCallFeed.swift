// OnlySkyModels — the tool calls of one response, handed from the task that reads its stream to the run's own task,
// which performs them (`PlannerBatch.run`) while the rest is still being written. A response that is already whole
// goes through the same feed: its calls are simply all there.
//
// Calls are asked for by position, so none is handed out twice or skipped. Once the response has ended in any way but
// `tool_use` (another stop reason, an error, a cancellation) no call is handed out any more, those already complete
// included: what ran ran, nothing further starts.
import Synchronization

final class PlannerCallFeed: Sendable {
    private enum End {
        /// The response stopped with `tool_use`: every call of it may run.
        case whole
        case broken
    }

    private struct State {
        var calls: [PlannerToolCall] = []
        var end: End?
        /// Who waits for the next call or the end: one at a time (the run's own task, or its race with the owner's
        /// words before the first call).
        var waiter: CheckedContinuation<Void, Never>?
    }

    private let state = Mutex(State())

    // MARK: - The reader's side

    func append(_ call: PlannerToolCall) {
        change { if $0.end == nil { $0.calls.append(call) } }
    }

    /// No call comes after this. `whole`: the response stopped with `tool_use`. The first end stands.
    func finish(whole: Bool) {
        change { if $0.end == nil { $0.end = whole ? .whole : .broken } }
    }

    private func change(_ body: (inout State) -> Void) {
        let waiter = state.withLock { state in
            body(&state)
            return state.waiter.take()
        }
        waiter?.resume()
    }

    // MARK: - The batch's side

    /// The call at `index` (the next one to run, never one further on), as soon as it is complete. nil when there is none
    /// (the response has ended), when no further call may start, or when the calling task is cancelled while waiting.
    func call(_ index: Int) async -> PlannerToolCall? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // Checked and registered under one lock: what arrives, or a cancellation, cannot slip in between.
                let ready = state.withLock { state in
                    if state.calls.indices.contains(index) || state.end != nil || Task.isCancelled { return true }
                    assert(state.waiter == nil, "one reader at a time")
                    state.waiter = continuation
                    return false
                }
                if ready { continuation.resume() }
            }
        } onCancel: {
            change { _ in }
        }
        return state.withLock { state in
            state.end != .broken && state.calls.indices.contains(index) ? state.calls[index] : nil
        }
    }

    /// The complete calls after `index`, and whether more may still come.
    func known(after index: Int) -> (calls: ArraySlice<PlannerToolCall>, more: Bool) {
        state.withLock { state in
            (state.end == .broken ? [] : state.calls.dropFirst(index + 1), state.end == nil)
        }
    }

    /// The response has ended and every call of it could run.
    var endedWhole: Bool { state.withLock { $0.end == .whole } }
}
