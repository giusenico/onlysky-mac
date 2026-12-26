// Runs a long task in the background with the user's own Claude Code ("task lunghi"):
// the official client, headless, in a fresh folder, with a minimal environment. OnlySky never reads,
// extracts or forwards the subscription credentials: Claude Code uses its own login.
import Foundation
import OnlySkyContract

public final class ClaudeCodeRunner: Sendable {
    public static var defaultTasksRoot: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return support.appendingPathComponent("OnlySky", isDirectory: true).appendingPathComponent("tasks", isDirectory: true)
    }

    public static let defaultTimeLimit: TimeInterval = 30 * 60
    /// How long a child may keep running after its final result before it is terminated.
    public static let exitGrace: TimeInterval = 10
    /// Spending cap of one task (USD), passed as `--max-budget-usd`: it matters when the owner's
    /// Claude Code bills an API key instead of the plan, which OnlySky's cost meter cannot see.
    public static let defaultMaxBudgetUSD: Double = ClaudeCodeInvocation.defaultMaxBudgetUSD
    /// How long stdout may stay open after the child (the group leader) has exited.
    static let outputGrace: TimeInterval = 2

    /// The allowlisted variables of this process (HOME, PATH, USER, LANG, LC_*, TMPDIR, TERM), read one
    /// by one: the rest of the environment, keys included, is never read.
    public static func inheritedEnvironment() -> [String: String] {
        ClaudeCodeInvocation.inheritedEnvironment()
    }

    private let locator: @Sendable () -> URL?
    private let tasksRoot: URL
    /// Beside the tasks, for what `ps` must not show (`TaskSettings`).
    private let settingsFolder: URL
    private let launcher: any ProcessLaunching
    private let environment: [String: String]
    private let timeLimit: TimeInterval
    private let maxBudgetUSD: Double
    private let sleep: @Sendable (TimeInterval) async throws -> Void
    private let active = ActiveRuns()

    /// Runs whose child has not finished yet (exited and stdout closed).
    var activeCount: Int { active.all().count }

    /// - Parameters:
    ///   - locator: finds the `claude` executable (default: `ClaudeBinaryLocator.locate()`).
    ///   - environment: the variables the child may inherit; only allowlisted names pass, and never a
    ///     key or token. The default reads only the allowlisted names of this process.
    ///   - maxBudgetUSD: the spending cap of each task (`--max-budget-usd`).
    ///   - sleep: the clock of the time limit (injected in tests).
    public init(
        locator: @escaping @Sendable () -> URL? = { ClaudeBinaryLocator.locate() },
        tasksRoot: URL = ClaudeCodeRunner.defaultTasksRoot,
        launcher: any ProcessLaunching = SystemProcessLauncher(),
        environment: [String: String] = ClaudeCodeRunner.inheritedEnvironment(),
        timeLimit: TimeInterval = ClaudeCodeRunner.defaultTimeLimit,
        maxBudgetUSD: Double = ClaudeCodeRunner.defaultMaxBudgetUSD,
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    ) {
        self.locator = locator
        self.tasksRoot = tasksRoot
        settingsFolder = tasksRoot.deletingLastPathComponent().appendingPathComponent("running", isDirectory: true)
        self.launcher = launcher
        self.environment = environment
        self.timeLimit = timeLimit
        self.maxBudgetUSD = maxBudgetUSD
        self.sleep = sleep
        TaskSettings.sweep(settingsFolder)
    }

    /// Starts `task` in a new folder `tasksRoot/<uuid>/` (mode 0700). The stream yields `started`, then
    /// `progress`, then exactly one `finished` or `failed`, and ends. Ending the stream early (the
    /// consumer is cancelled) terminates the child.
    public func run(task: String) -> AsyncStream<BackgroundTaskUpdate> {
        start(task, in: nil)
    }

    /// The same in `folder`, one of the owner's that they approved: Claude Code only looks, and `finished` carries the plan for `FolderWork`.
    /// `exceptions`: what they want left alone there, which it cannot open.
    public func run(task: String, in folder: URL, leaving exceptions: FolderExceptions = .none) -> AsyncStream<BackgroundTaskUpdate> {
        start(task, in: folder, leaving: exceptions)
    }

    private func start(_ task: String, in folder: URL?, leaving exceptions: FolderExceptions = .none) -> AsyncStream<BackgroundTaskUpdate> {
        let (stream, continuation) = AsyncStream.makeStream(of: BackgroundTaskUpdate.self)
        let run = BackgroundRun(continuation: continuation)
        continuation.onTermination = { reason in
            if case .cancelled = reason { run.finish(nil, terminating: true) }
        }
        guard let executable = locator() else {
            run.finish(.init(kind: .failed, text: RunnerMessages.notInstalled))
            return stream
        }
        let directory = folder ?? tasksRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let settings: TaskSettings?
        do {
            if folder == nil { try Self.createPrivateDirectory(directory, root: tasksRoot) }
            settings = exceptions.isEmpty ? nil : try TaskSettings(ReaderReach.settings(leaving: exceptions), in: settingsFolder)
        } catch {
            run.finish(.init(kind: .failed, text: RunnerMessages.folderFailed))
            return stream
        }
        let request = ProcessLaunchRequest(
            executable: executable,
            arguments: folder == nil ? ClaudeCodeInvocation.arguments(maxBudgetUSD: maxBudgetUSD) : ClaudeCodeInvocation.folderArguments(settings: settings?.file.path ?? ReaderReach.settings(), maxBudgetUSD: maxBudgetUSD),
            environment: ClaudeCodeInvocation.childEnvironment(from: environment),
            workingDirectory: directory,
            standardInput: ClaudeCodeInvocation.standardInput(task: task, leaving: exceptions)
        )
        let process: any LaunchedProcess
        do {
            process = try launcher.launch(request)
        } catch {
            settings?.remove()
            run.finish(.init(kind: .failed, text: RunnerMessages.launchFailed))
            return stream
        }

        run.attach(process)
        active.insert(run)
        run.yield(.init(kind: .started, text: directory.path))

        let timeLimit = timeLimit
        let sleep = sleep
        // The time limit holds until the child exits, even after its result (a child may hang there).
        let watchdog = Task {
            do { try await sleep(timeLimit) } catch { return }
            run.finish(.init(kind: .failed, text: RunnerMessages.timeLimit), terminating: true)
        }
        let active = active
        Task {
            var grace: Task<Void, Never>?
            // Once the child has exited, stdout has `outputGrace` seconds to end. A member of its group
            // that still holds it (and could keep the run active forever, blocking every later task) is
            // then signalled with the whole group, and the read end is closed.
            let outputWatch = Task {
                _ = await process.waitForExit()
                do { try await sleep(Self.outputGrace) } catch { return }
                process.terminateAfterExit()
            }
            for await line in process.lines {
                for update in ClaudeStreamParser.updates(for: line, wantsPlan: folder != nil) {
                    guard update.isTerminal else {
                        run.yield(update)
                        continue
                    }
                    run.finish(update)
                    // The result is in: the child has `exitGrace` seconds to exit on its own.
                    if grace == nil {
                        grace = Task {
                            do { try await sleep(Self.exitGrace) } catch { return }
                            run.terminate()
                        }
                    }
                }
            }
            outputWatch.cancel()
            let status = await process.waitForExit()
            settings?.remove()
            grace?.cancel()
            watchdog.cancel()
            run.finish(.init(kind: .failed, text: RunnerMessages.exitedWithoutResult(status)))
            active.remove(run) // only once the child has exited, so cancel() can still reach it
        }
        return stream
    }

    /// Terminates every task whose child is still running (and its process group), including a child
    /// that already printed its result. A task still streaming ends with `failed`.
    public func cancel() {
        for run in active.all() {
            run.finish(.init(kind: .failed, text: RunnerMessages.cancelled), terminating: true)
        }
    }

    private static func createPrivateDirectory(_ directory: URL, root: URL) throws {
        let manager = FileManager.default
        let privateMode: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try manager.createDirectory(at: root, withIntermediateDirectories: true, attributes: privateMode)
        try manager.setAttributes(privateMode, ofItemAtPath: root.path)
        try manager.createDirectory(at: directory, withIntermediateDirectories: false, attributes: privateMode)
        try manager.setAttributes(privateMode, ofItemAtPath: directory.path)
    }
}

enum RunnerMessages {
    static var notInstalled: String {
        tr("Claude Code non è installato o non lo trovo: installalo ed esegui il login, poi riprova.",
           "Claude Code isn’t installed, or I can’t find it: install it and log in, then try again.")
    }
    static var folderFailed: String { tr("Non riesco a creare la cartella del compito.", "I can’t create the task’s folder.") }
    static var launchFailed: String { tr("Non riesco ad avviare Claude Code.", "I can’t start Claude Code.") }
    static var cancelled: String { tr("Compito annullato.", "Task canceled.") }
    static var timeLimit: String {
        tr("Tempo massimo di 30 minuti superato: ho fermato il compito.",
           "The 30-minute limit has passed: I stopped the task.")
    }

    static var noPlan: String {
        tr("Non ho capito la risposta di Claude Code: non ho toccato nulla. Riprova.", "I couldn’t make sense of Claude Code’s answer: I touched nothing. Try again.")
    }
    static var planTooLong: String {
        tr("Sono troppi file per una volta sola: non ho toccato nulla. Chiedimi una parte della cartella.", "That’s too many files for one go: I touched nothing. Ask me for part of the folder.")
    }
    static var planLeaves: String {
        tr("Claude Code voleva toccare qualcosa che non deve (fuori dalla cartella, nascosto o dentro un'app)", "Claude Code wanted to touch something it mustn’t (outside the folder, hidden or inside an app)")
    }
    static func planTouches(_ name: String) -> String {
        tr("Claude Code voleva toccare «\(name)», che vuoi lasciare com'è", "Claude Code wanted to touch “\(name)”, which you want left as it is")
    }
    static var planChangesKind: String { tr("Claude Code voleva cambiare il tipo di un file", "Claude Code wanted to change what kind of file something is") }

    static func exitedWithoutResult(_ status: Int32) -> String {
        tr("Claude Code è terminato senza un risultato (codice \(status)).", "Claude Code ended without a result (code \(status)).")
    }
}

/// One run: its stream and its process. Guarantees a single terminal update, then the end of the stream.
///
/// The continuation is never called with `lock` held. The consumer's cancellation runs the stream's
/// `onTermination` (→ `finish`) on the cancelling thread while that thread holds the consumer task's
/// status lock, which a concurrent `continuation.yield` needs to resume the consumer: holding `lock`
/// across the yield would make the two threads wait on each other forever. So every call decides under
/// the lock (what to send, whether the run is now finished), queues it, and hands the queue to the
/// continuation outside the lock, one thread at a time (in order). Every method may run concurrently
/// with the others and re-entrantly from the continuation's callbacks.
final class BackgroundRun: @unchecked Sendable {
    private enum Emission {
        case update(BackgroundTaskUpdate)
        case end
    }

    private let lock = NSLock()
    private let continuation: AsyncStream<BackgroundTaskUpdate>.Continuation
    private var process: (any LaunchedProcess)?
    private var isFinished = false
    /// Decided, not yet handed to the continuation (in order).
    private var pending: [Emission] = []
    /// A thread is handing `pending` to the continuation; others only queue.
    private var isEmitting = false

    init(continuation: AsyncStream<BackgroundTaskUpdate>.Continuation) {
        self.continuation = continuation
    }

    /// Links the child to the run. If the run already ended (the consumer left during the launch),
    /// the child is terminated at once.
    func attach(_ process: any LaunchedProcess) {
        let finishedAlready: Bool = lock.withLock {
            self.process = process
            return isFinished
        }
        if finishedAlready { process.terminate() }
    }

    func yield(_ update: BackgroundTaskUpdate) {
        let mustEmit: Bool = lock.withLock {
            guard !isFinished else { return false }
            return enqueue([.update(update)])
        }
        if mustEmit { emitPending() }
    }

    /// Yields `update` (if any) as the last update and ends the stream, unless the run already finished.
    /// With `terminating`, also ends the child — always, even when the run had already finished (a
    /// child can hang after its result). `LaunchedProcess.terminate()` is idempotent.
    func finish(_ update: BackgroundTaskUpdate?, terminating: Bool = false) {
        let (mustEmit, toTerminate): (Bool, (any LaunchedProcess)?) = lock.withLock {
            var mustEmit = false
            if !isFinished {
                isFinished = true
                mustEmit = enqueue((update.map { [Emission.update($0)] } ?? []) + [.end])
            }
            return (mustEmit, terminating ? process : nil)
        }
        if mustEmit { emitPending() }
        toTerminate?.terminate()
    }

    /// Ends the child without touching the stream.
    func terminate() {
        lock.withLock { process }?.terminate()
    }

    /// With `lock` held: queues `emissions`; true when the caller must hand them over (nobody else is).
    private func enqueue(_ emissions: [Emission]) -> Bool {
        pending.append(contentsOf: emissions)
        guard !isEmitting else { return false }
        isEmitting = true
        return true
    }

    /// Hands the queue to the continuation in order, taking one emission at a time under the lock and
    /// calling the continuation without it. Emissions queued meanwhile by other threads are sent too.
    private func emitPending() {
        while true {
            let next: Emission? = lock.withLock {
                guard !pending.isEmpty else {
                    isEmitting = false
                    return nil
                }
                return pending.removeFirst()
            }
            switch next {
            case .update(let update): continuation.yield(update)
            case .end: continuation.finish()
            case nil: return
            }
        }
    }
}

/// The runs still alive, for `cancel()`.
final class ActiveRuns: @unchecked Sendable {
    private let lock = NSLock()
    private var runs: [ObjectIdentifier: BackgroundRun] = [:]

    func insert(_ run: BackgroundRun) {
        lock.withLock { runs[ObjectIdentifier(run)] = run }
    }

    func remove(_ run: BackgroundRun) {
        _ = lock.withLock { runs.removeValue(forKey: ObjectIdentifier(run)) }
    }

    func all() -> [BackgroundRun] {
        lock.withLock { Array(runs.values) }
    }
}
