import Synchronization
import Testing
@testable import OnlySkySpeech

@Suite("Concurrency helpers")
struct ConcurrencyTests {
    @Test("OnceLoader: concurrent callers share one load")
    func onceLoaderSharesLoad() async throws {
        let loads = Mutex(0)
        let gate = Gate()
        let loader = OnceLoader<Int> {
            loads.withLock { $0 += 1 }
            await gate.wait()
            return 42
        }
        let values = Task {
            try await withThrowingTaskGroup(of: Int.self) { group in
                for _ in 0..<10 { group.addTask { try await loader.value() } }
                var values: [Int] = []
                for try await value in group { values.append(value) }
                return values
            }
        }
        #expect(await eventually { loads.withLock { $0 } == 1 })
        gate.open()
        let results = try await values.value
        #expect(results == [Int](repeating: 42, count: 10))
        #expect(loads.withLock { $0 } == 1)
        #expect(loader.loadedValue == 42)
        _ = try await loader.value()
        #expect(loads.withLock { $0 } == 1)
    }

    @Test("OnceLoader: a failed load is retried on the next call")
    func onceLoaderRetriesAfterFailure() async throws {
        let attempts = Mutex(0)
        let loader = OnceLoader<String> {
            let attempt = attempts.withLock { value -> Int in
                value += 1
                return value
            }
            if attempt == 1 { throw LoadFailure() }
            return "ready"
        }
        await #expect(throws: LoadFailure.self) { _ = try await loader.value() }
        #expect(loader.loadedValue == nil)
        #expect(try await loader.value() == "ready")
        #expect(attempts.withLock { $0 } == 2)
    }

    @Test("AsyncSerialQueue never runs two operations at once")
    func serialQueueOrder() async throws {
        let queue = AsyncSerialQueue()
        let log = Mutex((order: [Int](), inFlight: 0, maxInFlight: 0))
        var tasks: [Task<Int, Error>] = []
        for index in 0..<10 {
            tasks.append(
                Task {
                    try await queue.run {
                        log.withLock { log in
                            log.inFlight += 1
                            log.maxInFlight = max(log.maxInFlight, log.inFlight)
                        }
                        await Task.yield()
                        log.withLock { log in
                            log.order.append(index)
                            log.inFlight -= 1
                        }
                        return index
                    }
                })
            // Give each task the chance to enqueue before the next one is created.
            await Task.yield()
        }
        for task in tasks { _ = try await task.value }
        #expect(log.withLock { $0.maxInFlight } == 1)
        #expect(log.withLock { $0.order.count } == 10)
    }

    @Test("AsyncSerialQueue: a failing operation does not block the next one")
    func serialQueueContinuesAfterError() async throws {
        let queue = AsyncSerialQueue()
        await #expect(throws: LoadFailure.self) { try await queue.run { () -> Int in throw LoadFailure() } }
        #expect(try await queue.run { 7 } == 7)
    }

    @Test("OneShotSignal: wait after fire returns at once; fire wakes every waiter")
    func oneShotSignal() async {
        let signal = OneShotSignal()
        let waiters = (0..<3).map { _ in Task { await signal.wait() } }
        #expect(!signal.isFired)
        signal.fire()
        signal.fire()
        for waiter in waiters { #expect(await finishes(waiter)) }
        await signal.wait()
        #expect(signal.isFired)
    }

    @Test("PrioritySerialQueue: one at a time; a caller cancelled while waiting leaves at once, never runs")
    func priorityQueueWaiting() async throws {
        let queue = PrioritySerialQueue()
        let gate = Gate()
        let ran = Mutex([String]())
        let first = Task { try await queue.run(.high) { ran.withLock { $0.append("first") }; await gate.wait() } }
        #expect(await eventually { ran.withLock { $0 } == ["first"] })
        let secondEnded = Mutex(false)
        let second = Task {
            defer { secondEnded.withLock { $0 = true } }
            try await queue.run(.low) { ran.withLock { $0.append("second") } }
        }
        try? await Task.sleep(for: .milliseconds(20))
        #expect(!secondEnded.withLock { $0 })  // waiting behind `first`
        second.cancel()
        let left = await eventually { secondEnded.withLock { $0 } }
        #expect(left)  // out of the queue while `first` still runs
        gate.open()
        if left {  // awaited only once ended, so a regression fails instead of hanging
            await #expect(throws: CancellationError.self) { try await second.value }
        }
        _ = try await first.value
        _ = try await queue.run(.low) { ran.withLock { $0.append("third") } }  // the queue keeps working
        #expect(ran.withLock { $0 } == ["first", "third"])
    }

    @Test("PrioritySerialQueue: cancelling the caller cancels its running operation, at either priority",
          arguments: [PrioritySerialQueue.Priority.high, .low])
    func priorityQueueRunning(priority: PrioritySerialQueue.Priority) async throws {
        let queue = PrioritySerialQueue()
        let gate = Gate()
        let started = Mutex(false)
        let running = Task {
            try await queue.run(priority) {
                started.withLock { $0 = true }
                await gate.wait()
                try Task.checkCancellation()
                return 1
            }
        }
        #expect(await eventually { started.withLock { $0 } })
        running.cancel()
        gate.open()
        await #expect(throws: CancellationError.self) { try await running.value }
        #expect(try await queue.run(.high) { 2 } == 2)
    }

    @Test("PrioritySerialQueue: a high operation runs before every low one not yet started (FIFO within each)")
    func priorityQueueOrder() async throws {
        let queue = PrioritySerialQueue()
        let gate = Gate()
        let ran = Mutex([String]())
        func enqueue(_ name: String, _ priority: PrioritySerialQueue.Priority) -> Task<Void, Error> {
            Task { try await queue.run(priority) { ran.withLock { $0.append(name) } } }
        }
        let first = Task { try await queue.run(.high) { ran.withLock { $0.append("H0") }; await gate.wait() } }
        #expect(await eventually { ran.withLock { $0 } == ["H0"] })
        var waiting: [Task<Void, Error>] = []
        for (name, priority) in [("L1", PrioritySerialQueue.Priority.low), ("L2", .low), ("H1", .high), ("H2", .high)] {
            waiting.append(enqueue(name, priority))
            try? await Task.sleep(for: .milliseconds(10))  // arrival order
        }
        gate.open()
        _ = try await first.value
        for task in waiting { _ = try await task.value }
        #expect(ran.withLock { $0 } == ["H0", "H1", "H2", "L1", "L2"])
    }

    @Test("PrioritySerialQueue: a high operation cancels the low one running, then runs as soon as it stops")
    func priorityQueuePreempts() async throws {
        let queue = PrioritySerialQueue()
        let gate = Gate()
        let events = Mutex([String]())
        let low = Task {
            try await queue.run(.low) {
                events.withLock { $0.append("low started") }
                await gate.wait()
                if Task.isCancelled { events.withLock { $0.append("low cancelled") } }
                try Task.checkCancellation()
            }
        }
        #expect(await eventually { events.withLock { $0 } == ["low started"] })
        let high = Task { try await queue.run(.high) { events.withLock { $0.append("high") } } }
        try? await Task.sleep(for: .milliseconds(20))
        #expect(events.withLock { $0 } == ["low started"])  // one at a time: waits for the low one to stop
        gate.open()
        await #expect(throws: CancellationError.self) { try await low.value }
        _ = try await high.value
        #expect(events.withLock { $0 } == ["low started", "low cancelled", "high"])
    }

    @Test("AsyncSerialQueue: a cancelled caller's operation still runs (stop must always happen)")
    func serialQueueIgnoresCancellation() async throws {
        let queue = AsyncSerialQueue()
        let ran = Mutex(false)
        let caller = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await queue.run { ran.withLock { $0 = true } }
        }
        _ = try await caller.value
        #expect(ran.withLock { $0 })
    }
}
