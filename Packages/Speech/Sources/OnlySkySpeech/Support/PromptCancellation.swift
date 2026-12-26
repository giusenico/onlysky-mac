import Synchronization

/// Runs `operation` in a task of its own and waits for it, but not past the caller's cancellation: then it
/// throws `CancellationError` at once, and the operation, told to cancel, ends unseen.
///
/// For work that cannot be interrupted once started (a Core ML prediction) and a caller that must not wait.
func untilCancelled<T: Sendable>(_ operation: @escaping @Sendable () async throws -> T) async throws -> T {
    let outcome = Outcome<T>()
    let task = Task {
        do {
            outcome.settle(.success(try await operation()))
        } catch {
            outcome.settle(.failure(error))
        }
    }
    return try await withTaskCancellationHandler {
        try await outcome.value()
    } onCancel: {
        task.cancel()
        outcome.settle(.failure(CancellationError()))
    }
}

/// Decodes one at a time in the two lanes of `PrioritySerialQueue`, which can be given up all together when one of them hangs: those running
/// or waiting end with `SpeechModelError.replaced`, and the next ones start in new lanes. The hung one ends unseen, if it ever does.
final class ReplaceableLanes: Sendable {
    private struct State {
        var queue = PrioritySerialQueue()
        var nextID = 0
        var giveUp: [Int: @Sendable () -> Void] = [:]
    }

    private let state = Mutex(State())

    var count: Int { state.withLock { $0.giveUp.count } }

    func run<T: Sendable>(
        _ priority: PrioritySerialQueue.Priority, _ operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        let outcome = Outcome<T>()
        let (id, task) = state.withLock { state in
            let queue = state.queue
            let task = Task {
                do {
                    outcome.settle(.success(try await queue.run(priority, operation)))
                } catch {
                    outcome.settle(.failure(error))
                }
            }
            state.nextID += 1
            state.giveUp[state.nextID] = {
                outcome.settle(.failure(SpeechModelError.replaced))
                task.cancel()
            }
            return (state.nextID, task)
        }
        defer { state.withLock { _ = $0.giveUp.removeValue(forKey: id) } }
        return try await withTaskCancellationHandler {
            try await outcome.value()
        } onCancel: {
            task.cancel()
        }
    }

    func replace() {
        let givenUp = state.withLock { state in
            defer { state = State(nextID: state.nextID) }
            return state.giveUp.values
        }
        for giveUp in givenUp { giveUp() }
    }
}

/// The first result given to it, for its one reader.
private final class Outcome<T: Sendable>: Sendable {
    private struct State {
        var result: Result<T, any Error>?
        var reader: CheckedContinuation<T, any Error>?
    }

    private let state = Mutex(State())

    func settle(_ result: Result<T, any Error>) {
        let reader = state.withLock { state -> CheckedContinuation<T, any Error>? in
            guard state.result == nil else { return nil }
            state.result = result
            return state.reader.take()
        }
        reader?.resume(with: result)
    }

    func value() async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            let result = state.withLock { state -> Result<T, any Error>? in
                if state.result == nil { state.reader = continuation }
                return state.result
            }
            if let result { continuation.resume(with: result) }
        }
    }
}
