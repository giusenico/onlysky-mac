// Test doubles for the background runner. No test launches a real process: every launch goes to
// `FakeLauncher`, which records the request and hands back a scripted `FakeProcess`.
import Foundation
import Testing
@testable import OnlySkyPlatform

/// What a fake process does once launched: emit `lines` on stdout, then exit with `exitCode`
/// (nil: keep running until terminated or told to exit).
struct ProcessScript: Sendable {
    var lines: [String] = []
    var exitCode: Int32? = 0
}

final class FakeProcess: LaunchedProcess, @unchecked Sendable {
    let lines: AsyncStream<String>
    private let continuation: AsyncStream<String>.Continuation
    private let lock = NSLock()
    private var code: Int32?
    private var waiters: [CheckedContinuation<Int32, Never>] = []
    private var terminations = 0
    private var groupTerminations = 0

    init(script: ProcessScript) {
        (lines, continuation) = AsyncStream.makeStream(of: String.self)
        for line in script.lines { continuation.yield(line) }
        if let exitCode = script.exitCode { exit(exitCode) }
    }

    var terminateCount: Int { lock.withLock { terminations } }
    var terminateAfterExitCount: Int { lock.withLock { groupTerminations } }

    func emit(_ line: String) {
        continuation.yield(line)
    }

    /// Closes stdout and reports the exit status (once).
    func exit(_ status: Int32) {
        let toResume: [CheckedContinuation<Int32, Never>] = lock.withLock {
            guard code == nil else { return [] }
            code = status
            defer { waiters = [] }
            return waiters
        }
        continuation.finish()
        for waiter in toResume { waiter.resume(returning: status) }
    }

    /// The leader exits, but stdout stays open (a member of its process group still holds it).
    func exitKeepingOutput(_ status: Int32) {
        let toResume: [CheckedContinuation<Int32, Never>] = lock.withLock {
            guard code == nil else { return [] }
            code = status
            defer { waiters = [] }
            return waiters
        }
        for waiter in toResume { waiter.resume(returning: status) }
    }

    func waitForExit() async -> Int32 {
        await withCheckedContinuation { waiter in
            let status: Int32? = lock.withLock {
                if let code { return code }
                waiters.append(waiter)
                return nil
            }
            if let status { waiter.resume(returning: status) }
        }
    }

    /// Like SIGTERM to the process group: the process ends with status 143.
    func terminate() {
        lock.withLock { terminations += 1 }
        exit(143)
    }

    /// Like signalling the group after the leader was reaped and closing the read end: stdout ends.
    func terminateAfterExit() {
        lock.withLock { groupTerminations += 1 }
        continuation.finish()
    }
}

final class FakeLauncher: ProcessLaunching, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [ProcessLaunchRequest] = []
    private var launched: [FakeProcess] = []
    private let script: ProcessScript
    private let failure: (any Error)?

    init(_ script: ProcessScript = .init(), failure: (any Error)? = nil) {
        self.script = script
        self.failure = failure
    }

    var requests: [ProcessLaunchRequest] { lock.withLock { recorded } }
    var processes: [FakeProcess] { lock.withLock { launched } }

    func launch(_ request: ProcessLaunchRequest) throws -> any LaunchedProcess {
        try lock.withLock {
            recorded.append(request)
            if let failure { throw failure }
            let process = FakeProcess(script: script)
            launched.append(process)
            return process
        }
    }
}

struct LaunchFailure: Error {}

/// A manual clock: each `sleep(seconds)` waits until the test calls `fire(seconds)` (or its task is
/// cancelled). Several sleeps can wait at once (the time limit and the exit grace). Records every duration.
final class ManualClock: @unchecked Sendable {
    private let lock = NSLock()
    private var requested: [TimeInterval] = []
    private var sleepers: [UUID: (seconds: TimeInterval, continuation: CheckedContinuation<Void, Error>)] = [:]
    private var cancelledEarly: Set<UUID> = []

    var requestedDurations: [TimeInterval] { lock.withLock { requested } }

    /// Whether a sleep of `seconds` is waiting now.
    func isWaiting(_ seconds: TimeInterval) -> Bool {
        lock.withLock { sleepers.values.contains { $0.seconds == seconds } }
    }

    var sleep: @Sendable (TimeInterval) async throws -> Void {
        { [self] seconds in
            let id = UUID()
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    let cancelled: Bool = lock.withLock {
                        requested.append(seconds)
                        if cancelledEarly.remove(id) != nil { return true }
                        sleepers[id] = (seconds, continuation)
                        return false
                    }
                    if cancelled { continuation.resume(throwing: CancellationError()) }
                }
            } onCancel: {
                let sleeper: CheckedContinuation<Void, Error>? = lock.withLock {
                    if let entry = sleepers.removeValue(forKey: id) { return entry.continuation }
                    cancelledEarly.insert(id)
                    return nil
                }
                sleeper?.resume(throwing: CancellationError())
            }
        }
    }

    /// Ends every sleep of `seconds` that is waiting now.
    func fire(_ seconds: TimeInterval) {
        let woken: [CheckedContinuation<Void, Error>] = lock.withLock {
            let ids = sleepers.filter { $0.value.seconds == seconds }.map(\.key)
            return ids.compactMap { sleepers.removeValue(forKey: $0)?.continuation }
        }
        for continuation in woken { continuation.resume() }
    }
}

/// A sleep that never returns until cancelled (no time limit reached in the test).
let neverSleep: @Sendable (TimeInterval) async throws -> Void = { _ in
    try await Task.sleep(for: .seconds(3600))
}

func makeTasksRoot() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("OnlySkyRunnerTests-\(UUID().uuidString)", isDirectory: true)
        .appendingPathComponent("tasks", isDirectory: true)
}

func removeTasksRoot(_ root: URL) {
    try? FileManager.default.removeItem(at: root.deletingLastPathComponent())
}

let fakeClaude = URL(fileURLWithPath: "/Users/test/.local/bin/claude")

let safeEnvironment = [
    "HOME": "/Users/test", "PATH": "/usr/bin:/bin", "USER": "test", "LANG": "it_IT.UTF-8",
    "LC_ALL": "it_IT.UTF-8", "LC_CTYPE": "UTF-8", "TMPDIR": "/var/folders/xy/T/", "TERM": "xterm-256color",
]

func makeRunner(
    _ launcher: FakeLauncher,
    tasksRoot: URL,
    binary: URL? = fakeClaude,
    environment: [String: String] = safeEnvironment,
    sleep: @escaping @Sendable (TimeInterval) async throws -> Void = neverSleep
) -> ClaudeCodeRunner {
    ClaudeCodeRunner(
        locator: { binary },
        tasksRoot: tasksRoot,
        launcher: launcher,
        environment: environment,
        sleep: sleep
    )
}

func collectUpdates(_ stream: AsyncStream<BackgroundTaskUpdate>) async -> [BackgroundTaskUpdate] {
    var updates: [BackgroundTaskUpdate] = []
    for await update in stream { updates.append(update) }
    return updates
}

/// Waits (up to 2 s) until `condition` holds.
func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<200 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

// MARK: - stream-json lines (shapes from https://code.claude.com/docs/en/headless and the Agent SDK types)

enum StreamLine {
    static let initEvent = #"{"type":"system","subtype":"init","session_id":"s1","tools":["Read","Edit"],"model":"claude-sonnet-5-5"}"#

    static func assistantText(_ text: String, parent: String? = nil) -> String {
        let parentField = parent.map { #""\#($0)""# } ?? "null"
        let escaped = String(decoding: try! JSONEncoder().encode(text), as: UTF8.self)
        return #"{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":\#(escaped)}]},"parent_tool_use_id":\#(parentField),"session_id":"s1"}"#
    }

    static func assistantToolUse(_ name: String) -> String {
        #"{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"t1","name":"\#(name)","input":{}}]},"parent_tool_use_id":null,"session_id":"s1"}"#
    }

    static let toolResult = #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]},"parent_tool_use_id":null}"#

    static let apiRetry = #"{"type":"system","subtype":"api_retry","attempt":1,"max_retries":10,"retry_delay_ms":500}"#

    static func success(_ result: String) -> String {
        let escaped = String(decoding: try! JSONEncoder().encode(result), as: UTF8.self)
        return #"{"type":"result","subtype":"success","is_error":false,"result":\#(escaped),"num_turns":3,"session_id":"s1"}"#
    }

    /// The result of a task started with `--json-schema`.
    static func plan(_ json: String) -> String {
        #"{"type":"result","subtype":"success","is_error":false,"result":"","structured_output":\#(json),"session_id":"s1"}"#
    }

    static func successWithError(_ result: String) -> String {
        let escaped = String(decoding: try! JSONEncoder().encode(result), as: UTF8.self)
        return #"{"type":"result","subtype":"success","is_error":true,"result":\#(escaped),"session_id":"s1"}"#
    }

    static func errorResult(_ subtype: String, errors: [String]) -> String {
        let escaped = String(decoding: try! JSONEncoder().encode(errors), as: UTF8.self)
        return #"{"type":"result","subtype":"\#(subtype)","is_error":true,"errors":\#(escaped),"session_id":"s1"}"#
    }
}
