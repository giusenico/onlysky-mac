// OnlySkyKit — small concurrency helpers: a locked value, and awaiting something that may ignore
// cancellation (a confirmation window) without letting it hold a cancelled turn.
import Foundation

/// A value behind an `NSLock`.
final class LockedState<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) {
        self.value = value
    }

    @discardableResult
    func withLock<Result>(_ body: (inout Value) throws -> Result) rethrows -> Result {
        lock.lock()
        defer { lock.unlock() }
        return try body(&value)
    }
}

/// A FIFO mutual exclusion for async code: one holder at a time, waiters resumed in arrival order.
final class AsyncLock: @unchecked Sendable {
    private let lock = NSLock()
    private var held = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            if held {
                waiters.append(continuation)
                lock.unlock()
            } else {
                held = true
                lock.unlock()
                continuation.resume()
            }
        }
    }

    /// Hands the lock to the next waiter, if any.
    func release() {
        lock.lock()
        guard !waiters.isEmpty else {
            held = false
            lock.unlock()
            return
        }
        let next = waiters.removeFirst()
        lock.unlock()
        next.resume()
    }
}

/// Awaits `operation`, but returns `fallback` as soon as the calling task is cancelled; the operation's
/// task is then cancelled and left to finish on its own.
func awaitUnlessCancelled<T: Sendable>(fallback: T, _ operation: @escaping @Sendable () async -> T) async -> T {
    let once = FirstResult<T>()
    return await withTaskCancellationHandler {
        await withCheckedContinuation { continuation in
            guard once.install(continuation) else { return }
            let work = Task { once.finish(await operation()) }
            once.onFinish { work.cancel() }
        }
    } onCancel: {
        once.finish(fallback)
    }
}

/// As `awaitUnlessCancelled`, racing `deadline` too: when it returns a value before `operation` ends, that
/// value is the result (nil means it stopped without falling, e.g. cancelled). Both tasks are cancelled once
/// a result exists; the operation is left to finish on its own.
func awaitUnlessCancelled<T: Sendable>(
    fallback: T, racing deadline: @escaping @Sendable () async -> T?, _ operation: @escaping @Sendable () async -> T
) async -> T {
    let once = FirstResult<T>()
    return await withTaskCancellationHandler {
        await withCheckedContinuation { continuation in
            guard once.install(continuation) else { return }
            let work = Task { once.finish(await operation()) }
            let timer = Task { if let value = await deadline() { once.finish(value) } }
            once.onFinish {
                work.cancel()
                timer.cancel()
            }
        }
    } onCancel: {
        once.finish(fallback)
    }
}

/// The first `finish` wins: resumes the continuation exactly once and runs the clean-up.
private final class FirstResult<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Never>?
    private var result: Value?
    private var cleanup: (() -> Void)?

    /// Installs the continuation; if a result already exists, resumes it at once and returns false.
    func install(_ continuation: CheckedContinuation<Value, Never>) -> Bool {
        lock.lock()
        if let result {
            lock.unlock()
            continuation.resume(returning: result)
            return false
        }
        self.continuation = continuation
        lock.unlock()
        return true
    }

    func onFinish(_ body: @escaping () -> Void) {
        lock.lock()
        if result != nil {
            lock.unlock()
            body()
            return
        }
        cleanup = body
        lock.unlock()
    }

    func finish(_ value: Value) {
        lock.lock()
        guard result == nil else {
            lock.unlock()
            return
        }
        result = value
        let continuation = self.continuation
        let cleanup = self.cleanup
        self.continuation = nil
        self.cleanup = nil
        lock.unlock()
        cleanup?()
        continuation?.resume(returning: value)
    }
}
