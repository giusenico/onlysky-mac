// OnlySkyKit — what is said of the background tasks, answered by the Mac alone and with no turn: which run, and since when; «ferma i compiti»,
// «ferma il compito delle ricette». What runs in front goes on. The same for the app's menu, by a click.
import Foundation
import OnlySkyCore

extension Session {
    // MARK: - For the app

    /// The ones running, oldest first.
    public var backgroundTasks: [BackgroundTaskSummary] {
        shared.withLock { $0.background }.map { BackgroundTaskSummary(id: $0.id, text: Messages.brief($0.work.task), startedAt: $0.startedAt) }
    }

    /// That one only. Nothing is said: whoever stops it sees it go.
    public func stopBackgroundTask(_ id: UUID) {
        stopBackground(shared.withLock { $0.background }.filter { $0.id == id })
    }

    // MARK: - Said

    /// «Che compiti hai in corso?», «a che punto sono i compiti?»: the Mac alone knows. False: `text` asks something else.
    func tellsBackgroundTasks(_ text: String) -> Bool {
        guard BackgroundQuestion.isAsked(text) else { return false }
        let now = timing.now()
        let jobs = shared.withLock { $0.background }
        tell(Messages.backgroundTasks(jobs.map(\.work.task), minutes: jobs.map { Int(now.timeIntervalSince($0.startedAt) / 60) }))
        return true
    }

    /// Those that `text` wants stopped; nil when it says something else, or to what runs in front: "stop the task", with a turn running.
    func backgroundStop(_ text: String) -> BackgroundStop? {
        let (runs, hasTasks) = shared.withLock { ($0.turn.map { !$0.isFinished } ?? false, !$0.background.isEmpty) }
        guard hasTasks || !runs, !deps.router.grammar.isStop(text, whileRunning: runs) else { return nil }
        return BackgroundStop(text)
    }

    /// `text` can only be about the tasks that are running now. School has «compiti» too: with none here, or with other words, it may be for
    /// somebody else.
    func isAboutRunningTasks(_ text: String) -> Bool {
        guard hasBackgroundTask else { return false }
        return switch backgroundStop(text) {
        case .all: true
        case .one(let words): !named(words).isEmpty
        case nil: BackgroundQuestion.isAsked(text)
        }
    }

    /// Not surely one of them: none stops, and those running are told.
    func stopsBackgroundTasks(_ text: String) -> Bool {
        guard let stop = backgroundStop(text) else { return false }
        let running = shared.withLock { $0.background }
        guard !running.isEmpty else {
            tell(Messages.backgroundTasks([]))
            return true
        }
        guard case .one(let words) = stop else {
            stopBackground(running)
            tell(running.count == 1 ? Messages.backgroundCancelled : Messages.backgroundsCancelled(running.count))
            return true
        }
        let named = named(words)
        guard let job = named.first, named.count == 1 else {
            tell(Messages.backgroundWhich(running.map(\.work.task)))
            return true
        }
        stopBackground([job])
        tell(Messages.backgroundStopped(job.work.task))
        return true
    }

    private func named(_ words: [String]) -> [BackgroundJob] {
        shared.withLock { $0.background }.filter { BackgroundStop.isAbout(words, task: $0.work.task) }
    }

    private func stopBackground(_ jobs: [BackgroundJob]) {
        jobs.forEach { $0.cancel() }
        removeFromBackground(jobs)
    }
}
