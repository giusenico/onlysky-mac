import Foundation

/// Everything needed to start a child process directly (never through a shell).
public struct ProcessLaunchRequest: Equatable, Sendable {
    public var executable: URL
    /// Arguments after the executable name, each passed as one argv entry.
    public var arguments: [String]
    /// The child's complete environment: nothing else is inherited.
    public var environment: [String: String]
    public var workingDirectory: URL
    /// What the child reads on its standard input, then the end of it; nil: nothing. The place for the owner's words:
    /// any account on the Mac can read the arguments of a process (`ps`).
    public var standardInput: Data?

    public init(
        executable: URL, arguments: [String], environment: [String: String], workingDirectory: URL, standardInput: Data? = nil
    ) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        self.workingDirectory = workingDirectory
        self.standardInput = standardInput
    }
}

/// A running child process.
public protocol LaunchedProcess: AnyObject, Sendable {
    /// Standard output, line by line. Ends when the child closes it.
    var lines: AsyncStream<String> { get }
    /// The exit status (128 + signal number when killed by a signal).
    func waitForExit() async -> Int32
    /// Ends the child and its process group (SIGTERM, then SIGKILL if it does not exit).
    func terminate()
    /// For a child that has exited while its stdout is still open (another member of its process group
    /// holds it): signals the whole group even though the leader was reaped (SIGTERM, then SIGKILL after
    /// 5 s) and closes the read end, so `lines` ends. Called by the runner only after `waitForExit()`.
    func terminateAfterExit()
}

extension LaunchedProcess {
    /// Default for doubles that need nothing more than `terminate()`.
    public func terminateAfterExit() {
        terminate()
    }
}

/// Starts child processes. The runner's tests use a fake: none of them launches a real process.
public protocol ProcessLaunching: Sendable {
    func launch(_ request: ProcessLaunchRequest) throws -> any LaunchedProcess
}
