// OnlySkyKit — the closures of an `EscalationContext`: calls run one at a time, and once the handler has returned they are inert, even if
// it kept them.
import Foundation

final class EscalationBridge: Sendable {
    private let serial = AsyncLock()
    private let closed = LockedState(false)

    /// Runs `body` alone; after `close()`, returns `fallback` without running it.
    func call<Value: Sendable>(closed fallback: Value, _ body: () async -> Value) async -> Value {
        await serial.acquire()
        defer { serial.release() }
        guard !closed.withLock({ $0 }) else { return fallback }
        return await body()
    }

    /// Runs `body` beside a call still running (it touches only state with its own lock); after `close()`,
    /// returns `fallback` without running it.
    func beside<Value>(closed fallback: Value, _ body: () -> Value) -> Value {
        guard !closed.withLock({ $0 }) else { return fallback }
        return body()
    }

    /// Makes later calls inert and waits for a call still running.
    func close() async {
        closed.withLock { $0 = true }
        await serial.acquire()
        serial.release()
    }
}
