import CoreGraphics
import Foundation
import Synchronization

/// The exclusion filter of each display (`ExclusionFilterCache`), built when a capture needs it or a little ahead (`prepare`):
/// listing the applications takes some 40 ms, and most captures come right after an action, seconds after the last one.
/// Whoever needs a filter that is being built waits for that one.
final class ExclusionFilterSource<Filter: Sendable>: Sendable {
    typealias Building = Task<Filter, any Error>

    private struct State {
        var excluded: Set<String>
        var cache = ExclusionFilterCache<Filter>()
        var building: [CGDirectDisplayID: (task: Building, generation: Int, startedAt: TimeInterval)] = [:]
    }

    private let state: Mutex<State>
    private let now: @Sendable () -> TimeInterval
    private let build: @Sendable (_ display: CGDirectDisplayID, _ excluded: Set<String>) async throws -> Filter

    /// `excluded`: normalized (`CaptureExclusion.normalize`). `build` lists the applications and makes the filter without theirs.
    init(
        excluded: Set<String>, now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        build: @escaping @Sendable (_ display: CGDirectDisplayID, _ excluded: Set<String>) async throws -> Filter
    ) {
        state = Mutex(State(excluded: excluded))
        self.now = now
        self.build = build
    }

    var excluded: Set<String> { state.withLock { $0.excluded } }

    func setExcluded(_ bundleIDs: Set<String>) {
        state.withLock { state in
            guard bundleIDs != state.excluded else { return }
            state.excluded = bundleIDs
            state.cache.invalidate()
        }
    }

    /// An application was launched: no filter from before is given any more, nor waited for.
    func invalidate() {
        state.withLock { $0.cache.invalidate() }
    }

    func filter(for display: CGDirectDisplayID) async throws -> Filter {
        let time = now()
        if let ready = state.withLock({ $0.cache.filter(display: display, exclusions: $0.excluded, now: time) }) { return ready }
        return try await building(display).value
    }

    /// Builds the filter now unless there is one that will last a while (half its life at least).
    @discardableResult
    func prepare(_ display: CGDirectDisplayID) -> Building? {
        let time = now()
        let lasts = state.withLock { state in
            state.cache.filter(display: display, exclusions: state.excluded, now: time + state.cache.lifetime / 2) != nil
        }
        return lasts ? nil : building(display)
    }

    /// The build going on for `display`, or a new one: also when an application was launched since that one began, or when it has
    /// taken as long as a filter lives (the system may never answer).
    func building(_ display: CGDirectDisplayID) -> Building {
        let time = now()
        return state.withLock { state in
            let generation = state.cache.generation
            if let going = state.building[display], going.generation == generation, time - going.startedAt < state.cache.lifetime {
                return going.task
            }
            let excluded = state.excluded
            let task = Building { [weak self, build] in
                let result: Result<Filter, any Error>
                do { result = .success(try await build(display, excluded)) } catch { result = .failure(error) }
                self?.built(result, display: display, excluded: excluded, generation: generation, startedAt: time)
                return try result.get()
            }
            state.building[display] = (task, generation, time)
            return task
        }
    }

    private func built(
        _ result: Result<Filter, any Error>, display: CGDirectDisplayID, excluded: Set<String>, generation: Int, startedAt: TimeInterval
    ) {
        let time = now()
        state.withLock { state in
            if let going = state.building[display], going.generation == generation, going.startedAt == startedAt { state.building[display] = nil }
            if case .success(let filter) = result {
                state.cache.store(filter, display: display, exclusions: excluded, now: time, resolvedAt: generation)
            }
        }
    }
}
