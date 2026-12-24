// Small concurrency primitives shared by the speech components.
import Foundation
import Synchronization

/// One-shot event. `wait()` returns once `fire()` has been called, immediately if it already was.
/// Firing more than once is harmless.
final class OneShotSignal: Sendable {
    private struct State {
        var fired = false
        var waiters: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    var isFired: Bool { state.withLock { $0.fired } }

    func wait() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let resumeNow = state.withLock { state -> Bool in
                if state.fired { return true }
                state.waiters.append(continuation)
                return false
            }
            if resumeNow { continuation.resume() }
        }
    }

    func fire() {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, Never>] in
            guard !state.fired else { return [] }
            state.fired = true
            let waiters = state.waiters
            state.waiters = []
            return waiters
        }
        for waiter in waiters { waiter.resume() }
    }
}

/// Runs async operations one at a time, in the order `run` was called.
///
/// Used where the underlying engine is stateful (Silero's recurrent state) or not documented as safe for
/// overlapping calls (FluidAudio's `AsrManager` shares Core ML buffers between calls).
final class AsyncSerialQueue: Sendable {
    private let tail = Mutex<Task<Void, Never>?>(nil)

    func run<T: Sendable>(_ operation: @escaping @Sendable () async throws -> T) async throws -> T {
        let task: Task<T, Error> = tail.withLock { tail in
            let previous = tail
            let task = Task<T, Error> {
                await previous?.value
                return try await operation()
            }
            tail = Task { _ = try? await task.value }
            return task
        }
        return try await task.value
    }
}

/// One operation at a time, with two lanes: a waiting `.high` operation always runs before every waiting
/// `.low` one (first come, first served within a lane), and a `.high` arrival cancels the `.low` operation
/// running, then waits for it to stop. Cancellation reaches the operation: a caller cancelled while waiting
/// leaves the queue at once without running, and cancelling the caller of a running operation cancels it.
///
/// For decodes: finals are `.high`, partial transcripts `.low` (pointless once a final needs the model).
/// Not for start/stop bookkeeping, which must always run (`AsyncSerialQueue`).
final class PrioritySerialQueue: Sendable {
    enum Priority: Sendable { case high, low }

    private struct Waiter {
        let id: UInt64
        let continuation: CheckedContinuation<Void, Error>
    }

    private struct State {
        var nextID: UInt64 = 0
        var busy = false
        var high: [Waiter] = []
        var low: [Waiter] = []
        /// Cancels the `.low` operation running, if one is.
        var cancelRunningLow: (@Sendable () -> Void)?
    }

    private let state = Mutex(State())

    func run<T: Sendable>(
        _ priority: Priority, _ operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await acquire(priority)
        defer { release() }
        try Task.checkCancellation()
        switch priority {
        case .high:
            return try await operation()
        case .low:
            // Its own task, so a `.high` arrival can cancel it; the caller's cancellation is forwarded.
            let task = Task<T, Error> {
                try Task.checkCancellation()
                return try await operation()
            }
            let preempted = state.withLock { state -> Bool in
                state.cancelRunningLow = { task.cancel() }
                return !state.high.isEmpty
            }
            if preempted { task.cancel() }
            return try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
        }
    }

    /// Returns holding the queue, or throws `CancellationError` (never holding it).
    private func acquire(_ priority: Priority) async throws {
        let id = state.withLock { state -> UInt64 in
            state.nextID += 1
            return state.nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let (outcome, preempt) = state.withLock {
                    state -> (Result<Void, Error>?, (@Sendable () -> Void)?) in
                    // Checked under the lock: a cancellation after this finds the waiter in its lane.
                    if Task.isCancelled { return (.failure(CancellationError()), nil) }
                    if !state.busy {
                        state.busy = true
                        return (.success(()), nil)
                    }
                    let waiter = Waiter(id: id, continuation: continuation)
                    switch priority {
                    case .high:
                        state.high.append(waiter)
                        return (nil, state.cancelRunningLow)
                    case .low:
                        state.low.append(waiter)
                        return (nil, nil)
                    }
                }
                preempt?()
                if let outcome { continuation.resume(with: outcome) }
            }
        } onCancel: {
            let waiter = state.withLock { state -> Waiter? in
                if let index = state.high.firstIndex(where: { $0.id == id }) { return state.high.remove(at: index) }
                if let index = state.low.firstIndex(where: { $0.id == id }) { return state.low.remove(at: index) }
                return nil
            }
            waiter?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Hands the queue to the next waiter (high lane first), or frees it.
    private func release() {
        let next = state.withLock { state -> Waiter? in
            state.cancelRunningLow = nil
            if !state.high.isEmpty { return state.high.removeFirst() }
            if !state.low.isEmpty { return state.low.removeFirst() }
            state.busy = false
            return nil
        }
        next?.continuation.resume()
    }
}

/// Loads a value once. Concurrent callers share the same load; a failed load is forgotten so a later
/// call can retry (for example after the network comes back).
final class OnceLoader<Value: Sendable>: Sendable {
    private enum State {
        case idle
        case loading(Task<Value, Error>)
        case loaded(Value)
    }

    private enum Next {
        case ready(Value)
        case wait(Task<Value, Error>)
    }

    private let state = Mutex<State>(.idle)
    private let load: @Sendable () async throws -> Value

    init(_ load: @escaping @Sendable () async throws -> Value) {
        self.load = load
    }

    /// The loaded value, or `nil` if loading has not finished successfully.
    var loadedValue: Value? {
        state.withLock { state in
            if case .loaded(let value) = state { return value }
            return nil
        }
    }

    func value() async throws -> Value {
        try await value(using: load)
    }

    /// `value` takes the place of the loaded one, for the calls from now on.
    func replace(with value: Value) {
        state.withLock { $0 = .loaded(value) }
    }

    /// Like `value()`, but if nothing is loaded or loading, loads with `load` instead of the stored closure.
    /// A load already in flight is shared whatever closure started it.
    func value(using load: @escaping @Sendable () async throws -> Value) async throws -> Value {
        let next: Next = state.withLock { state in
            switch state {
            case .loaded(let value):
                return .ready(value)
            case .loading(let task):
                return .wait(task)
            case .idle:
                let task = Task<Value, Error> { try await load() }
                state = .loading(task)
                return .wait(task)
            }
        }
        switch next {
        case .ready(let value):
            return value
        case .wait(let task):
            do {
                let value = try await task.value
                state.withLock { state in
                    if case .loading(let current) = state, current == task { state = .loaded(value) }
                }
                return value
            } catch {
                state.withLock { state in
                    if case .loading(let current) = state, current == task { state = .idle }
                }
                throw error
            }
        }
    }
}

/// A model that is either loaded from the local cache, never touching the network, or downloaded on an
/// explicit request. Both paths share one loaded instance and one load in flight; a failed load can be
/// retried.
final class LocalFirstModel<Value: Sendable>: Sendable {
    typealias Load = @Sendable () async throws -> Value

    private let loader: OnceLoader<Value>
    private let isCached: @Sendable () -> Bool
    private let loadFromCache: Load
    private let download: Load

    /// - Parameters:
    ///   - isCached: whether the model files are on disk (a file check, no I/O beyond that).
    ///   - loadFromCache: loads from disk; must not use the network.
    ///   - download: downloads if needed, then loads.
    init(isCached: @escaping @Sendable () -> Bool, loadFromCache: @escaping Load, download: @escaping Load) {
        self.isCached = isCached
        self.loadFromCache = loadFromCache
        self.download = download
        loader = OnceLoader(download)
    }

    var loadedValue: Value? { loader.loadedValue }

    /// Loads the model only if it is already on disk; otherwise returns `nil` without any network request.
    func loadIfCached() async throws -> Value? {
        if let value = loader.loadedValue { return value }
        guard isCached() else { return nil }
        return try await loader.value(using: loadFromCache)
    }

    /// Loads the model from disk again, in the place of the one in use. False, with no network request, if it is not on disk.
    func reloadIfCached() async throws -> Bool {
        guard isCached() else { return false }
        loader.replace(with: try await loadFromCache())
        return true
    }

    /// Explicit preparation: loads from disk if cached, otherwise downloads (first run) and loads.
    func prepare() async throws -> Value {
        if let value = loader.loadedValue { return value }
        return try await loader.value(using: isCached() ? loadFromCache : download)
    }
}
