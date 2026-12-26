// OnlySkyKit — one background task of the session (`Session+Background`): what it was asked, its consumer, how it ended.
import Foundation
import OnlySkyContract
import OnlySkyPlatform

/// What a background task is asked to do, and where.
struct BackgroundWork: Equatable, Sendable {
    struct Folder: Equatable, Sendable {
        let named: NamedFolder
        let url: URL
        /// What they want left alone in it.
        var except = FolderExceptions.none
    }

    let task: String
    /// The folder of the owner's it works in (`TurnRun+FolderWork`); nil: the empty one made for it.
    var folder: Folder?
}

/// One background task, as the app lists it.
public struct BackgroundTaskSummary: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let text: String
    public let startedAt: Date

    public init(id: UUID, text: String, startedAt: Date) {
        self.id = id
        self.text = text
        self.startedAt = startedAt
    }
}

/// How launching a background task went.
enum BackgroundLaunch: Equatable, Sendable {
    /// Running; the session keeps it and announces how it ends.
    case started
    /// It could not start; carries a readable message.
    case failed(String)
    /// As many as there may be are running (`Session.maxBackgroundTasks`): nothing was launched.
    case busy
}

/// A running background task: the session's task consuming its updates. After a settings change it goes on in the session that takes the
/// place of its own (`Session+Handover`): what it has to say goes to the one it belongs to at that moment.
final class BackgroundJob: Sendable {
    let id = UUID()
    let work: BackgroundWork
    let startedAt: Date
    private let state: LockedState<State>
    private let home: LockedState<Home>

    private struct State {
        var task: Task<Void, Never>?
        var cancelled = false
        var ending: JournalTask
    }

    private struct Home {
        weak var session: Session?
        /// Between two sessions: what it says waits for the next.
        var isMoving = false
        var waiting: [@Sendable (Session) -> Void] = []
    }

    init(_ work: BackgroundWork, of session: Session) {
        self.work = work
        startedAt = session.timing.now()
        state = LockedState(State(ending: JournalTask(work)))
        home = LockedState(Home(session: session))
    }

    /// `line` to its session, in order. The lock is held meanwhile, so that `leave()` never finds one half said: `line` must not wait for anything.
    func tell(_ line: @escaping @Sendable (Session) -> Void) {
        home.withLock { home in
            if home.isMoving {
                home.waiting.append(line)
            } else if let session = home.session {
                line(session)
            }
        }
    }

    func leave() {
        home.withLock { $0.isMoving = true }
    }

    func arrive(in session: Session) {
        home.withLock { home in
            home.session = session
            home.isMoving = false
            defer { home.waiting = [] }
            home.waiting.forEach { $0(session) }
        }
    }

    var isCancelled: Bool { state.withLock { $0.cancelled } }

    /// What the journal keeps of it. Its result is nil while it runs.
    var ending: JournalTask {
        get { state.withLock { $0.ending } }
        set { state.withLock { $0.ending = newValue } }
    }

    /// Claude Code reported a result, and what it proposed for a folder was carried out; false while running, and after a failure or
    /// cancellation.
    var succeeded: Bool { ending.result == .done }

    /// Returns once the consumer has ended (after a cancellation: the runner has terminated the process).
    func ended() async {
        let task = state.withLock { $0.task }
        await task?.value
    }

    /// Binds the consumer; cancels it at once if `cancel()` came first.
    func attach(_ task: Task<Void, Never>) {
        let cancelNow = state.withLock { state -> Bool in
            state.task = task
            return state.cancelled
        }
        if cancelNow { task.cancel() }
    }

    func cancel() {
        let task = state.withLock { state -> Task<Void, Never>? in
            state.cancelled = true
            return state.task
        }
        task?.cancel()
    }
}
