// OnlySkyModels — a planner run's first request, sent before the run starts.
//
// The host sends it while it still finds out whether the sentence is over and whom it was for. Its response is read as it arrives and
// kept in memory: no call of it runs and no word of it is shown unless a run takes it. A run takes it only if its own first request
// would be exactly the same one; otherwise it is dropped and the run asks for itself. Dropped, or let go untaken, it is cancelled, and
// the client reports what it had used until then, like any interrupted response.
import Foundation
import OnlySkyContract

public final class PlannerAhead: @unchecked Sendable {
    private enum State {
        case sent(AsyncThrowingStream<ResponseStreamEvent, Error>)
        case taken, dropped
    }

    private let request: MessageRequest
    private let lock = NSLock()
    private var state: State

    init(request: MessageRequest, response: AsyncThrowingStream<ResponseStreamEvent, Error>) {
        self.request = request
        state = .sent(response)
    }

    /// A run answered its first request with it.
    public var isTaken: Bool {
        lock.withLock { if case .taken = state { true } else { false } }
    }

    /// The response to `request`, once; nil when it is not the request that was sent. Either way nothing is kept here.
    func take(for request: MessageRequest) -> AsyncThrowingStream<ResponseStreamEvent, Error>? {
        lock.withLock {
            guard case .sent(let response) = state else { return nil }
            guard request == self.request else {
                state = .dropped
                return nil
            }
            state = .taken
            return response
        }
    }

    /// Stops it, unless a run has taken it: the response's stream cancels its request once nobody holds it.
    public func cancel() {
        let dropped = lock.withLock { () -> State in
            defer { if case .sent = state { state = .dropped } }
            return state
        }
        // Let go outside the lock: its end runs the client's own code.
        _ = dropped
    }
}

extension ComputerUsePlanner {
    /// Sends now the first request of `runReport` with these same arguments; pass the result in `observation.ahead` of that run. nil when
    /// the screen's frame cannot be sent.
    public func askAhead(
        goal: String, startEscalated: Bool, context: String?, alreadyDone: String?, observation: PlannerObservation, mode: PlannerMode
    ) -> PlannerAhead? {
        guard Self.isUsable(observation.frame) else { return nil }
        let context = PlannerBackground(recentTurns: context, preferences: preferences)
        let conversation = Self.opening(goal: goal, context: context, alreadyDone: alreadyDone, observation: observation, mode: mode)
        let request = request(model: startEscalated ? models.escalation : models.primary, conversation, mode: mode, severalDisplays: observation.frame.displays.hasOthers)
        return PlannerAhead(request: request, response: client.streamWithContentBlocks(request))
    }
}
