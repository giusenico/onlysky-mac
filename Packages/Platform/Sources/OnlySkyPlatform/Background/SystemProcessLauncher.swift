// Starts a child with posix_spawn: the executable directly (no shell), argv entries passed as they
// are, only the given environment, stdin from the request's text or /dev/null, its own process group (so terminate() reaches
// everything it started), default signal dispositions, no inherited file descriptors (CLOEXEC default in
// the child, FD_CLOEXEC on OnlySky's own pipe ends so no other spawn can inherit them), and none of
// OnlySky's privacy permissions (see `disclaim`). Every setup call
// is checked: a failure ends the launch with a readable error instead of a child with a broken setup.
// Unit tests of the runner use a fake launcher; `ChildPermissionTests` and `ChildInputTests` start `/bin/sleep`,
// `/bin/cat` and `/usr/bin/true` with this one.
import Darwin
import Foundation
import os

public struct SystemProcessLauncher: ProcessLaunching {
    public init() {}

    public func launch(_ request: ProcessLaunchRequest) throws -> any LaunchedProcess {
        try SpawnedProcess(request)
    }
}

public enum ProcessLaunchError: Error, Equatable, Sendable, CustomStringConvertible {
    case pipeFailed(Int32)
    case spawnFailed(Int32)
    /// A setup call before the spawn failed (`step` names it; `code` is its errno-style result).
    case setupFailed(step: String, code: Int32)

    public var description: String {
        switch self {
        case .pipeFailed(let code): "Could not create a pipe for the child process (error \(code))."
        case .spawnFailed(let code): "Could not start the child process (error \(code))."
        case .setupFailed(let step, let code): "Could not prepare the child process: \(step) failed (error \(code))."
        }
    }
}

final class SpawnedProcess: LaunchedProcess, @unchecked Sendable {
    private static let log = Logger(subsystem: "OnlySky", category: "ClaudeCodeRunner")
    /// SIGKILL follows SIGTERM after this delay if the child is still alive.
    static let killDelay: TimeInterval = 5
    /// A line longer than this is dropped (not a stream-json message the runner can use).
    static let maxLineBytes = 16 * 1024 * 1024
    static let stderrTailBytes = 4096

    let lines: AsyncStream<String>
    let pid: pid_t
    private let lock = NSLock()
    private var status: Int32?
    private var waiters: [CheckedContinuation<Int32, Never>] = []
    private var terminationRequested = false
    private var groupSignalledAfterExit = false
    /// Stops the stdout and stderr readers and the stdin writer, which then close their ends.
    private let wake: ReaderWake

    init(_ request: ProcessLaunchRequest) throws {
        var output: [Int32] = [-1, -1]
        var errors: [Int32] = [-1, -1]
        guard pipe(&output) == 0 else { throw ProcessLaunchError.pipeFailed(errno) }
        guard pipe(&errors) == 0 else {
            let code = errno
            close(output[0])
            close(output[1])
            throw ProcessLaunchError.pipeFailed(code)
        }
        // Without a text to give, the child reads /dev/null.
        let text = request.standardInput ?? Data()
        var input: [Int32] = []
        if !text.isEmpty {
            input = [-1, -1]
            guard pipe(&input) == 0 else {
                let code = errno
                (output + errors).forEach { close($0) }
                throw ProcessLaunchError.pipeFailed(code)
            }
        }
        var spawned = false
        defer {
            // The child's ends are always closed here; the parent's ends only when the launch failed.
            close(output[1])
            close(errors[1])
            if let readEnd = input.first { close(readEnd) }
            if !spawned {
                close(output[0])
                close(errors[0])
                if let writeEnd = input.last { close(writeEnd) }
            }
        }
        for descriptor in output + errors + input {
            try Self.check(fcntl(descriptor, F_SETFD, FD_CLOEXEC) == -1 ? errno : 0, "fcntl(FD_CLOEXEC)")
        }
        if let writeEnd = input.last {
            // A child that exits before reading it all: the write fails, and no SIGPIPE ends OnlySky.
            try Self.check(fcntl(writeEnd, F_SETNOSIGPIPE, 1) == -1 ? errno : 0, "fcntl(F_SETNOSIGPIPE)")
            try Self.check(fcntl(writeEnd, F_SETFL, O_NONBLOCK) == -1 ? errno : 0, "fcntl(O_NONBLOCK)")
        }
        wake = try ReaderWake()

        var actions: posix_spawn_file_actions_t?
        try Self.check(posix_spawn_file_actions_init(&actions), "posix_spawn_file_actions_init")
        defer { posix_spawn_file_actions_destroy(&actions) }
        if let readEnd = input.first {
            try Self.check(posix_spawn_file_actions_adddup2(&actions, readEnd, STDIN_FILENO), "posix_spawn_file_actions_adddup2(stdin)")
        } else {
            try Self.check(posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0), "posix_spawn_file_actions_addopen")
        }
        try Self.check(posix_spawn_file_actions_adddup2(&actions, output[1], STDOUT_FILENO), "posix_spawn_file_actions_adddup2(stdout)")
        try Self.check(posix_spawn_file_actions_adddup2(&actions, errors[1], STDERR_FILENO), "posix_spawn_file_actions_adddup2(stderr)")
        try Self.check(posix_spawn_file_actions_addchdir(&actions, request.workingDirectory.path), "posix_spawn_file_actions_addchdir")

        var attributes: posix_spawnattr_t?
        try Self.check(posix_spawnattr_init(&attributes), "posix_spawnattr_init")
        defer { posix_spawnattr_destroy(&attributes) }
        let flags = POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK
        try Self.check(posix_spawnattr_setflags(&attributes, Int16(flags)), "posix_spawnattr_setflags")
        try Self.check(posix_spawnattr_setpgroup(&attributes, 0), "posix_spawnattr_setpgroup")
        var defaults = sigset_t()
        sigfillset(&defaults)
        try Self.check(posix_spawnattr_setsigdefault(&attributes, &defaults), "posix_spawnattr_setsigdefault")
        var mask = sigset_t()
        sigemptyset(&mask)
        try Self.check(posix_spawnattr_setsigmask(&attributes, &mask), "posix_spawnattr_setsigmask")
        try Self.disclaim(&attributes)

        let path = request.executable.path
        let argv = [path] + request.arguments
        let envp = request.environment.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
        var child: pid_t = 0
        let result = Self.withCStrings(argv) { argvPointer in
            Self.withCStrings(envp) { envpPointer in
                posix_spawn(&child, path, &actions, &attributes, argvPointer, envpPointer)
            }
        }
        guard result == 0 else { throw ProcessLaunchError.spawnFailed(result) }
        spawned = true

        pid = child
        lines = Self.lineStream(reading: output[0], wake: wake)
        Self.drainStandardError(errors[0], wake: wake)
        if let writeEnd = input.last { Self.feedStandardInput(writeEnd, with: text, wake: wake) }
        startWaiting()
    }

    func waitForExit() async -> Int32 {
        await withCheckedContinuation { waiter in
            let known: Int32? = lock.withLock {
                if let status { return status }
                waiters.append(waiter)
                return nil
            }
            if let known { waiter.resume(returning: known) }
        }
    }

    /// SIGTERM to the whole process group, then SIGKILL to the whole group after `killDelay`, whether or
    /// not the leader is still alive: a grandchild may outlive it. A group id stays reserved while any
    /// member is alive; when none is left, kill fails with ESRCH, which is harmless. Termination starts
    /// only while the leader has not been reaped (so the group id is still ours when SIGTERM goes out);
    /// the residual risk is the id being reused by a new group leader within the 5 s, which needs the
    /// system's pid counter to wrap in that time. Idempotent: only the first call signals.
    func terminate() {
        let shouldSignal: Bool = lock.withLock {
            guard status == nil, !terminationRequested else { return false }
            terminationRequested = true
            return true
        }
        guard shouldSignal else { return }
        let group = pid
        kill(-group, SIGTERM)
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.killDelay) {
            kill(-group, SIGKILL)
        }
    }

    /// After the leader has been reaped while stdout is still open: SIGTERM to the whole group, SIGKILL
    /// after `killDelay`, and the readers stop and close their read ends. The member holding stdout keeps
    /// the group id reserved while it is in the group. If it left the group and no member is alive, the
    /// id is free again: the residual risk is a new group leader having reused it, which needs the
    /// system's pid counter to wrap since this child started. Before the leader is reaped this is
    /// `terminate()`. Idempotent.
    func terminateAfterExit() {
        let reaped: Bool? = lock.withLock {
            guard status != nil else { return false }
            guard !groupSignalledAfterExit else { return nil }
            groupSignalledAfterExit = true
            return true
        }
        switch reaped {
        case false?:
            terminate()
        case true?:
            let group = pid
            kill(-group, SIGTERM)
            DispatchQueue.global().asyncAfter(deadline: .now() + Self.killDelay) {
                kill(-group, SIGKILL)
            }
            wake.signal()
        case nil:
            return
        }
    }

    typealias Disclaim = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32

    /// Makes the child answer for itself in the eyes of the system's privacy permissions. Without it macOS
    /// holds OnlySky responsible, and any file at the place `claude` is looked for would see the screen and
    /// use Accessibility with OnlySky's permissions, unasked. The call is not in the public headers: if a
    /// future system has not got it, the child is not started.
    static func disclaim(_ attributes: inout posix_spawnattr_t?, with call: Disclaim? = systemDisclaim) throws {
        guard let call else { throw ProcessLaunchError.setupFailed(step: "responsibility_spawnattrs_setdisclaim", code: ENOSYS) }
        try check(call(&attributes, 1), "responsibility_spawnattrs_setdisclaim")
    }

    static var systemDisclaim: Disclaim? {
        let everyImage = UnsafeMutableRawPointer(bitPattern: -2)
        return dlsym(everyImage, "responsibility_spawnattrs_setdisclaim").map { unsafeBitCast($0, to: Disclaim.self) }
    }

    /// Throws `setupFailed` for a non-zero result of a setup call (posix_spawn APIs return the error
    /// number; for fcntl the caller passes errno).
    static func check(_ code: Int32, _ step: String) throws {
        guard code == 0 else { throw ProcessLaunchError.setupFailed(step: step, code: code) }
    }

    // MARK: - Exit status

    private func startWaiting() {
        let child = pid
        Thread.detachNewThread { [self] in
            var raw: Int32 = 0
            while waitpid(child, &raw, 0) == -1 && errno == EINTR {}
            let decoded = Self.exitStatus(raw)
            let toResume: [CheckedContinuation<Int32, Never>] = lock.withLock {
                status = decoded
                defer { waiters = [] }
                return waiters
            }
            for waiter in toResume { waiter.resume(returning: decoded) }
        }
    }

    /// The exit code, or 128 + the signal number for a child ended by a signal (shell convention).
    static func exitStatus(_ raw: Int32) -> Int32 {
        let signal = raw & 0x7f
        return signal == 0 ? (raw >> 8) & 0xff : 128 + signal
    }

    // MARK: - Pipes

    /// Waits until `descriptor` is ready for `events` (true) or `wake` was signalled or poll failed (false).
    /// Only the thread that owns `descriptor` ever closes it, so its number cannot be reused under a
    /// pending read or write.
    private static func waitReady(_ descriptor: Int32, for events: Int32 = POLLIN, wake: ReaderWake) -> Bool {
        var fds = [pollfd(fd: descriptor, events: Int16(events), revents: 0),
                   pollfd(fd: wake.readEnd, events: Int16(POLLIN), revents: 0)]
        while true {
            let ready = poll(&fds, 2, -1)
            if ready < 0 && errno == EINTR { continue }
            guard ready > 0, fds[1].revents == 0 else { return false }
            if fds[0].revents != 0 { return true }
        }
    }

    private static func lineStream(reading descriptor: Int32, wake: ReaderWake) -> AsyncStream<String> {
        let (stream, continuation) = AsyncStream.makeStream(of: String.self)
        Thread.detachNewThread {
            var pending = Data()
            var chunk = [UInt8](repeating: 0, count: 64 * 1024)
            while waitReady(descriptor, wake: wake) {
                let count = read(descriptor, &chunk, chunk.count)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { break }
                pending.append(contentsOf: chunk[0..<count])
                while let newline = pending.firstIndex(of: 0x0A) {
                    continuation.yield(String(decoding: pending[pending.startIndex..<newline], as: UTF8.self))
                    pending.removeSubrange(pending.startIndex...newline)
                }
                if pending.count > maxLineBytes { pending.removeAll() }
            }
            if !pending.isEmpty { continuation.yield(String(decoding: pending, as: UTF8.self)) }
            close(descriptor)
            continuation.finish()
        }
        return stream
    }

    /// Writes `text` to the child, then closes the pipe, which is how the child knows that there is no more. On a
    /// thread of its own: a child that does not read leaves the pipe full until it exits. One that exits or closes
    /// its input before the end gets no more.
    private static func feedStandardInput(_ descriptor: Int32, with text: Data, wake: ReaderWake) {
        Thread.detachNewThread {
            var rest = text
            while !rest.isEmpty, waitReady(descriptor, for: POLLOUT, wake: wake) {
                let count = rest.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
                if count < 0 && (errno == EINTR || errno == EAGAIN) { continue }
                guard count > 0 else { break }
                rest = rest.dropFirst(count)
            }
            close(descriptor)
        }
    }

    /// Reads stderr so the child never blocks on a full pipe; keeps only the tail, logged as private data.
    private static func drainStandardError(_ descriptor: Int32, wake: ReaderWake) {
        Thread.detachNewThread {
            var tail = Data()
            var chunk = [UInt8](repeating: 0, count: 4096)
            while waitReady(descriptor, wake: wake) {
                let count = read(descriptor, &chunk, chunk.count)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { break }
                tail.append(contentsOf: chunk[0..<count])
                if tail.count > stderrTailBytes { tail.removeFirst(tail.count - stderrTailBytes) }
            }
            close(descriptor)
            if !tail.isEmpty {
                log.debug("claude stderr tail: \(String(decoding: tail, as: UTF8.self), privacy: .private)")
            }
        }
    }

    private static func withCStrings<Result>(
        _ strings: [String],
        _ body: (UnsafePointer<UnsafeMutablePointer<CChar>?>) -> Result
    ) -> Result {
        let pointers: [UnsafeMutablePointer<CChar>?] = strings.map { strdup($0) } + [nil]
        defer { pointers.forEach { free($0) } }
        return pointers.withUnsafeBufferPointer { body($0.baseAddress!) }
    }
}

/// A pipe whose only use is to wake the threads that read and write the pipes of one child: once a byte is
/// written, they stop and close their ends. Both ends stay open while the process object or such a
/// thread holds this, so the single write can never hit a pipe without a reader (no SIGPIPE).
final class ReaderWake: @unchecked Sendable {
    let readEnd: Int32
    private let writeEnd: Int32
    private let lock = NSLock()
    private var signalled = false

    init() throws {
        var ends: [Int32] = [-1, -1]
        guard pipe(&ends) == 0 else { throw ProcessLaunchError.pipeFailed(errno) }
        for end in ends where fcntl(end, F_SETFD, FD_CLOEXEC) == -1 {
            let code = errno
            close(ends[0])
            close(ends[1])
            throw ProcessLaunchError.setupFailed(step: "fcntl(FD_CLOEXEC)", code: code)
        }
        readEnd = ends[0]
        writeEnd = ends[1]
    }

    func signal() {
        let first: Bool = lock.withLock {
            defer { signalled = true }
            return !signalled
        }
        guard first else { return }
        var byte: UInt8 = 1
        _ = write(writeEnd, &byte, 1)
    }

    deinit {
        close(readEnd)
        close(writeEnd)
    }
}
