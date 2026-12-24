import Foundation

/// For calls into the system that may never come back, and that a cancellation does not stop.
enum TimeLimit {
    /// A capture takes some tens of milliseconds.
    static let captureMs = 4_000

    /// What `operation` gives, or nil once `milliseconds` are over or the caller is cancelled. The operation is cancelled then, and
    /// left to end on its own if it takes no notice.
    static func within<T: Sendable>(milliseconds: Int, _ operation: @escaping @Sendable () async -> T) async -> T? {
        let (values, first) = AsyncStream<T?>.makeStream()
        let work = Task { first.yield(await operation()) }
        let limit = Task {
            guard (try? await Task.sleep(for: .milliseconds(max(milliseconds, 0)))) != nil else { return }
            first.yield(nil)
        }
        defer {
            work.cancel()
            limit.cancel()
        }
        for await value in values { return value }
        return nil
    }
}
