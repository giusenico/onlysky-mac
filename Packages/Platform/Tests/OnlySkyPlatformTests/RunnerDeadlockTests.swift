// No stream owner in the package may call into its AsyncStream continuation while holding its own lock.
// The consumer's cancellation runs the stream's `onTermination` on the cancelling thread while that
// thread holds the consumer task's status lock, which a concurrent `yield`/`finish` needs to resume the
// consumer: an `onTermination` that waits for the owner's lock then deadlocks against it. These stress
// tests race the two for a few thousand iterations under a watchdog. Fakes only: no real process, no
// event tap, no input, no Keychain.
import Dispatch
import Foundation
import Testing
@testable import OnlySkyPlatform

/// Runs `iterations` of `body` on a dedicated thread (it may be the one that blocks) and fails as soon
/// as the loop stops advancing for `stallSeconds`.
enum DeadlockStress {
    static let iterations = 3000
    static let stallSeconds = 1.0

    static func run(_ name: String, body: @escaping @Sendable (_ iteration: Int) -> String?) {
        let completed = Locked(0)
        let failure = Locked<String?>(nil)
        let done = DispatchSemaphore(value: 0)
        let stress = Thread {
            for iteration in 0..<iterations {
                if let problem = body(iteration) {
                    failure.value = problem
                    break
                }
                completed.value += 1
            }
            done.signal()
        }
        stress.name = "OnlySky.DeadlockStress.\(name)"
        stress.start()

        var lastCount = -1
        var lastProgress = DispatchTime.now().uptimeNanoseconds
        while done.wait(timeout: .now() + 0.05) == .timedOut {
            let count = completed.value
            let now = DispatchTime.now().uptimeNanoseconds
            if count != lastCount {
                lastCount = count
                lastProgress = now
            } else if Double(now - lastProgress) / 1e9 > stallSeconds {
                Issue.record("deadlock (\(name)): no progress for \(stallSeconds) s at iteration \(count) of \(iterations)")
                return
            }
        }
        #expect(failure.value == nil)
        #expect(completed.value == iterations)
    }

    static func spin(nanoseconds: UInt64) {
        let until = DispatchTime.now().uptimeNanoseconds + nanoseconds
        while DispatchTime.now().uptimeNanoseconds < until {}
    }

    /// Spins until `condition` holds; false after 1 s.
    static func spinUntil(_ condition: () -> Bool) -> Bool {
        let deadline = DispatchTime.now().uptimeNanoseconds + 1_000_000_000
        while !condition() {
            if DispatchTime.now().uptimeNanoseconds > deadline { return false }
        }
        return true
    }
}

/// A second thread that runs one job at a time as soon as it is posted (no dispatch latency), so two
/// actions can be lined up within microseconds of each other.
final class SpinWorker: @unchecked Sendable {
    private let job = Locked<(@Sendable () -> Void)?>(nil)
    private let stopped = Locked(false)

    init() {
        let thread = Thread { [job, stopped] in
            while !stopped.value {
                if let work = job.value {
                    work()
                    job.value = nil
                }
            }
        }
        thread.start()
    }

    func post(_ work: @escaping @Sendable () -> Void) { job.value = work }
    var isIdle: Bool { job.value == nil }
    func shutDown() { stopped.value = true }
}

@Suite("Cancelling a stream's consumer at the worst moment never deadlocks")
struct RunnerDeadlockTests {
    /// The cancellation is spread over this window after the racing action starts, so that some
    /// iterations land exactly inside it.
    static let sweepNanoseconds: UInt64 = 60_000

    @Test("background runner: a few thousand consumers, each cancelled as the final result is yielded")
    func cancelAtLastUpdate() {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let launcher = FakeLauncher(ProcessScript(lines: [], exitCode: nil))
        let runner = makeRunner(launcher, tasksRoot: root)
        DeadlockStress.run("runner") { iteration in
            let stream = runner.run(task: "x")
            guard launcher.processes.count == iteration + 1, let process = launcher.processes.last else {
                return "no fake process launched at iteration \(iteration)"
            }
            let received = Locked(0)
            let ended = DispatchSemaphore(value: 0)
            let consumer = Task.detached {
                for await _ in stream { received.value += 1 }
                ended.signal()
            }
            // `started` is buffered: once it is consumed, the consumer suspends waiting for the next update.
            guard DeadlockStress.spinUntil({ received.value >= 1 }) else { return "started never consumed at \(iteration)" }
            DeadlockStress.spin(nanoseconds: 5_000)
            process.emit(StreamLine.success("ok")) // the reader yields the final result on another thread…
            DeadlockStress.spin(nanoseconds: UInt64.random(in: 0...Self.sweepNanoseconds))
            consumer.cancel() // …while this thread runs the stream's onTermination (it finishes the run)
            process.exit(0)
            guard ended.wait(timeout: .now() + DeadlockStress.stallSeconds) == .success else {
                return "the consumer's stream never ended at iteration \(iteration)"
            }
            return nil
        }
    }

    @Test("event tap monitor: stop() racing the consumer's cancellation (session without a tap)")
    func stopRacingCancellation() {
        let monitor = EventTapMonitor()
        let worker = SpinWorker()
        defer { worker.shutDown() }
        DeadlockStress.run("event tap") { iteration in
            let stream = monitor.startWithoutTap()
            let entered = Locked(false)
            let ended = DispatchSemaphore(value: 0)
            let consumer = Task.detached {
                entered.value = true
                for await _ in stream {}
                ended.signal()
            }
            guard DeadlockStress.spinUntil({ entered.value }) else { return "consumer never started at \(iteration)" }
            DeadlockStress.spin(nanoseconds: 5_000) // suspended in next(), waiting for an event
            let delay = UInt64.random(in: 0...20_000)
            worker.post { DeadlockStress.spin(nanoseconds: delay); consumer.cancel() } // onTermination → stop(ifCurrent:)
            DeadlockStress.spin(nanoseconds: UInt64.random(in: 0...20_000))
            monitor.stop() // finishes the stream: resumes the waiting consumer
            guard ended.wait(timeout: .now() + DeadlockStress.stallSeconds) == .success,
                  DeadlockStress.spinUntil({ worker.isIdle }) else {
                return "stream or cancellation stuck at iteration \(iteration)"
            }
            return nil
        }
    }
}
