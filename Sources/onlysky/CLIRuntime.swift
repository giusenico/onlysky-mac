// Shared plumbing of the CLI commands.
import Foundation

enum CLI {
    static func printError(_ text: String) {
        FileHandle.standardError.write(Data((text + "\n").utf8))
    }

    /// Exits with a usage error.
    static func usageError(_ text: String) -> Never {
        printError(text)
        exit(64)
    }

    /// Runs `body` off the main thread while the main run loop keeps spinning (AppKit and Accessibility
    /// state stays fresh, main-actor hops are serviced), then exits with the code it returns.
    static func runAsync(_ body: @escaping @Sendable () async -> Int32) -> Never {
        setvbuf(stdout, nil, _IOLBF, 0)
        Task.detached {
            let code = await body()
            DispatchQueue.main.async { exit(code) }
        }
        // A run loop with no sources returns at once: a timer keeps it blocking instead of spinning.
        let keepAlive = Timer(timeInterval: 3_600, repeats: true) { _ in }
        RunLoop.main.add(keepAlive, forMode: .default)
        while true {
            _ = RunLoop.main.run(mode: .default, before: .distantFuture)
        }
    }
}
