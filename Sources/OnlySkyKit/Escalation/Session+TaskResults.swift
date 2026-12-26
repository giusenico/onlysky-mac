// OnlySkyKit — what the background tasks left to look at: «aprilo», «mostramelo» right after one ended, «apri la cartella del compito» later too.
// A file opens with the owner's own app when that does nothing else (`SafetyGate.opensFile`); anything else is shown in the Finder. In memory only.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform

struct TaskResult: Sendable {
    let task: String
    let files: TaskFiles
}

struct TaskResults: Sendable {
    private static let most = 10
    /// How long after its end «aprilo» is about it.
    private static let freshSeconds: TimeInterval = 300

    private var all: [TaskResult] = []
    /// Until when the last one is what was last spoken of; nil once anything else was asked.
    private var freshUntil: Date?

    /// Nil: a task ended with nothing to look at, so «aprilo» is about none.
    mutating func note(_ result: TaskResult?, now: Date) {
        freshUntil = result == nil ? nil : now.addingTimeInterval(Self.freshSeconds)
        if let result { all = (all + [result]).suffix(Self.most) }
    }

    mutating func otherwise() { freshUntil = nil }

    mutating func putBefore(_ earlier: TaskResults) {
        if all.isEmpty { freshUntil = earlier.freshUntil }
        all = (earlier.all + all).suffix(Self.most)
    }

    func wanted(by request: TaskResultRequest, now: Date) -> TaskResult? {
        guard let words = request.task else { return freshUntil.map { now < $0 } == true ? all.last : nil }
        return all.last { BackgroundStop.isAbout(words, task: $0.task) }
    }
}

extension Session {
    /// `files`: what the task left; nil when it did not get that far. Gives the names to tell the owner: none where nothing can be opened.
    @discardableResult
    func noteResult(of work: BackgroundWork, _ files: TaskFiles?) -> [String] {
        guard deps.folders != nil else { return [] }
        let now = timing.now()
        // An owner's folder is always worth a look, an empty one is not.
        let result = files.flatMap { work.folder == nil && $0.names.isEmpty ? nil : TaskResult(task: work.task, files: $0) }
        shared.withLock { $0.taskResults.note(result, now: now) }
        return result?.files.names ?? []
    }

    /// What `text` wants to see of a task that has ended, and how; nil when it is about something else.
    func taskResult(_ text: String) -> (result: TaskResult, request: TaskResultRequest)? {
        guard mode == .act, deps.folders != nil, let request = TaskResultRequest(text) else { return nil }
        let now = timing.now()
        return shared.withLock { $0.taskResults.wanted(by: request, now: now) }.map { ($0, request) }
    }
}

extension TurnRun {
    func showsTaskResult() async -> Bool {
        guard mode == .act, let folders = deps.folders, let (result, request) = session.taskResult(utterance) else {
            session.shared.withLock { $0.taskResults.otherwise() }
            return false
        }
        record(.instant([]))
        let files = result.files
        let only = files.names.count == 1 ? files.names.first.flatMap { name in files.url(of: name).map { (name: name, url: $0) } } : nil
        let opens = only.map { !request.wantsFolder && SafetyGate.opensFile(named: $0.name) } ?? false
        recorder.record.actions.append(opens ? "open_task_file" : "show_task_folder")
        guard !isCancelled else { return true }
        if let only, opens {
            note(folders.open(only.url), Messages.taskFileOpened(only.name))
        } else {
            note(folders.show(only?.url, files.folder), Messages.taskFolderShown(only.flatMap { request.wantsFolder ? nil : $0.name }))
        }
        return true
    }

    private func note(_ done: Bool, _ line: String) {
        recorder.record.outcomes.append(done ? "ok" : "failed")
        if done { speak(line) } else { fail(Messages.taskFilesGone) }
    }
}
