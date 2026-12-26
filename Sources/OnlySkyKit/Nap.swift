// OnlySkyKit — the sleep of what goes on for as long as nothing happens: until its time comes, or until somebody says that something has
// changed. Nobody has to look every moment whether it has.
import Foundation

final class Nap: Sendable {
    /// However many times it was woken since it slept, it wakes once.
    private let wakings: AsyncStream<Void>
    private let waker: AsyncStream<Void>.Continuation

    init() { (wakings, waker) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1)) }

    func wake() { waker.yield() }

    /// For one task at a time. `duration` nil: until it is woken. A cancelled task goes on at once.
    func rest(_ duration: Duration?, _ sleep: @escaping @Sendable (Duration) async -> Void) async {
        let alarm = duration.map { duration in
            Task { [waker] in
                await sleep(duration)
                if !Task.isCancelled { waker.yield() }
            }
        }
        var wakings = wakings.makeAsyncIterator()
        _ = await wakings.next()
        alarm?.cancel()
    }
}
