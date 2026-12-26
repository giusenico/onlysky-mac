// The time of what goes on while nothing happens (`SessionTiming.rest`): it passes when the test says so, and counts who wakes.
import Foundation
@testable import OnlySkyKit

final class QuietTime: Sendable {
    private struct Sleeper {
        let id: Int
        let until: Date
        let wake: CheckedContinuation<Void, Never>
    }

    private struct State {
        var lastID = 0
        var sleepers: [Sleeper] = []
        /// Cancelled before they slept.
        var cancelled: Set<Int> = []
        var wakeUps = 0
    }

    /// The session's.
    let clock: Locked<Date>
    private let state = Locked(State())

    init(_ clock: Locked<Date> = Locked(Date(timeIntervalSince1970: 1_000_000))) { self.clock = clock }

    /// How many sleeps have come to their end.
    var wakeUps: Int { state.current.wakeUps }
    var sleepers: Int { state.current.sleepers.count }

    @Sendable func rest(_ duration: Duration) async {
        let until = clock.current.addingTimeInterval(duration / .seconds(1))
        let id = state.withLock { state in
            state.lastID += 1
            return state.lastID
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let isOver = state.withLock { state in
                    if state.cancelled.remove(id) != nil { return true }
                    state.sleepers.append(Sleeper(id: id, until: until, wake: continuation))
                    return false
                }
                if isOver { continuation.resume() }
            }
        } onCancel: {
            state.withLock { state -> CheckedContinuation<Void, Never>? in
                guard let index = state.sleepers.firstIndex(where: { $0.id == id }) else {
                    state.cancelled.insert(id)
                    return nil
                }
                return state.sleepers.remove(at: index).wake
            }?.resume()
        }
    }

    /// At once: whoever slept until then wakes.
    func pass(ms: Int) { move(to: clock.current.addingTimeInterval(Double(ms) / 1_000)) }

    /// Moment by moment: whoever wakes is back asleep before the next one does. False when somebody is not.
    func pass(minutes: Double) async -> Bool {
        let end = clock.current.addingTimeInterval(minutes * 60)
        while let next = state.current.sleepers.map(\.until).min(), next <= end {
            let before = sleepers
            move(to: max(next, clock.current))
            guard await eventually({ sleepers >= before }) else { return false }
        }
        move(to: end)
        return true
    }

    private func move(to date: Date) {
        clock.withLock { $0 = date }
        let due = state.withLock { state in
            let due = state.sleepers.filter { $0.until <= date }
            state.sleepers.removeAll { $0.until <= date }
            state.wakeUps += due.count
            return due
        }
        due.forEach { $0.wake.resume() }
    }
}
