import Foundation
import OnlySkyContract
import Synchronization
import Testing
@testable import OnlySkySpeech

/// Ticks are driven by hand (`sleep: nil` disables the timer), except in the one test that checks the timer.
@Suite("RollingTranscriber")
struct RollingTranscriberTests {
    private func manual(_ fake: FakeTranscriber) -> RollingTranscriber {
        RollingTranscriber(transcriber: fake, intervalMs: 250, sleep: nil)
    }

    @Test("emits growing partials, then a final transcript with isFinal == true")
    func growingPartialsThenFinal() async throws {
        let fake = FakeTranscriber()
        let rolling = manual(fake)

        rolling.append(silence(seconds: 0.1))
        await rolling.tick()?.value
        rolling.append(silence(seconds: 0.1))
        await rolling.tick()?.value
        rolling.append(silence(seconds: 0.1))

        let final = try await rolling.finish()
        let partials = await collect(rolling.partials)

        #expect(partials.map(\.text) == ["w1", "w1 w2"])
        #expect(partials.allSatisfy { !$0.isFinal })
        #expect(partials.allSatisfy { $0.language == "it" })
        #expect(final == Transcript(text: "w1 w2 w3", language: "it", isFinal: true))
        // Every decode re-reads the whole utterance buffer.
        #expect(fake.snapshot.calls.map(\.count) == [1_600, 3_200, 4_800])
    }

    @Test("a tick without new audio does not decode")
    func noNewAudioNoDecode() async throws {
        let fake = FakeTranscriber()
        let rolling = manual(fake)

        #expect(rolling.tick() == nil)  // nothing appended yet
        rolling.append(silence(seconds: 0.1))
        await rolling.tick()?.value
        #expect(rolling.tick() == nil)  // nothing new since the last decode
        #expect(fake.snapshot.calls.count == 1)
        _ = try await rolling.finish()
    }

    @Test("never starts a decode while one is in flight")
    func noOverlappingDecodes() async throws {
        let gate = Gate()
        let fake = FakeTranscriber(gate: gate)
        let rolling = manual(fake)

        rolling.append(silence(seconds: 0.1))
        let first = try #require(rolling.tick())
        #expect(await eventually { fake.snapshot.inFlight == 1 })

        rolling.append(silence(seconds: 0.1))
        #expect(rolling.tick() == nil)  // in flight: skipped
        #expect(rolling.tick() == nil)

        gate.open()
        await first.value
        // Audio arrived during the decode, so the next tick decodes again.
        let second = try #require(rolling.tick())
        await second.value

        #expect(fake.snapshot.calls.map(\.count) == [1_600, 3_200])
        #expect(fake.snapshot.maxInFlight == 1)
        _ = try await rolling.finish()
        #expect(fake.snapshot.maxInFlight == 1)
    }

    @Test("skips a partial identical to the previous one")
    func skipsDuplicatePartials() async throws {
        let fake = FakeTranscriber(text: { _ in "ciao" })
        let rolling = manual(fake)

        rolling.append(silence(seconds: 0.1))
        await rolling.tick()?.value
        rolling.append(silence(seconds: 0.1))
        await rolling.tick()?.value

        let final = try await rolling.finish()
        let partials = await collect(rolling.partials)
        #expect(partials.map(\.text) == ["ciao"])
        #expect(final.text == "ciao")
        #expect(final.isFinal)
    }

    @Test("does not emit empty partials")
    func noEmptyPartials() async throws {
        let fake = FakeTranscriber()  // under 0.1 s → ""
        let rolling = manual(fake)
        rolling.append(silence(seconds: 0.05))
        await rolling.tick()?.value
        _ = try await rolling.finish()
        #expect(await collect(rolling.partials).isEmpty)
    }

    @Test("finish waits for the in-flight decode, decodes once more and yields nothing further")
    func finishWaitsForInFlightDecode() async throws {
        let gate = Gate()
        let fake = FakeTranscriber(gate: gate)
        let rolling = manual(fake)

        rolling.append(silence(seconds: 0.2))
        _ = try #require(rolling.tick())
        #expect(await eventually { fake.snapshot.inFlight == 1 })

        let finishing = Task { try await rolling.finish() }
        #expect(await eventually { rolling.isFinished })
        // The final decode must not start while the partial decode is still running.
        #expect(fake.snapshot.calls.count == 1)

        gate.open()
        let final = try await finishing.value

        #expect(final == Transcript(text: "w1 w2", language: "it", isFinal: true))
        #expect(fake.snapshot.calls.count == 2)
        #expect(fake.snapshot.maxInFlight == 1)
        // The partial that completed after finish() was called is not emitted.
        #expect(await collect(rolling.partials).isEmpty)
    }

    @Test("after finish, appends and ticks are ignored and the partials stream is finished")
    func ignoresInputAfterFinish() async throws {
        let fake = FakeTranscriber()
        let rolling = manual(fake)
        rolling.append(silence(seconds: 0.1))
        _ = try await rolling.finish()

        rolling.append(silence(seconds: 0.1))
        #expect(rolling.tick() == nil)
        #expect(fake.snapshot.calls.count == 1)
        #expect(await collect(rolling.partials).isEmpty)
    }

    @Test("finish on an empty buffer returns an empty final transcript without decoding")
    func finishEmptyBuffer() async throws {
        let fake = FakeTranscriber()
        let rolling = manual(fake)
        let final = try await rolling.finish()
        #expect(final == Transcript(text: "", language: nil, isFinal: true))
        #expect(fake.snapshot.calls.isEmpty)
    }

    @Test("caps the buffer at 30 s, keeping the most recent audio")
    func capsBufferAt30Seconds() async throws {
        let fake = FakeTranscriber()
        let rolling = manual(fake)
        // 31 s of audio, each sample holding its own index, appended in 40 ms chunks.
        let total = 31 * 16_000
        var start = 0
        while start < total {
            let end = min(start + 640, total)
            rolling.append((start..<end).map(Float.init))
            start = end
        }

        _ = try await rolling.finish()
        let decoded = try #require(fake.snapshot.calls.last)
        #expect(decoded.count == 30 * 16_000)
        #expect(decoded.first == Float(16_000))  // the oldest second was dropped
        #expect(decoded.last == Float(total - 1))
    }

    @Test("a decode error on a partial is not fatal; finish still returns the final transcript")
    func partialErrorIsNotFatal() async throws {
        let flaky = FlakyTranscriber(failingCalls: [0])
        let rolling = RollingTranscriber(transcriber: flaky, intervalMs: 250, sleep: nil)
        rolling.append(silence(seconds: 0.1))
        await rolling.tick()?.value
        let final = try await rolling.finish()
        #expect(final.text == "ok")
        #expect(final.isFinal)
        #expect(await collect(rolling.partials).isEmpty)
    }

    @Test("finish propagates an error from the final decode")
    func finishPropagatesError() async throws {
        let flaky = FlakyTranscriber(failingCalls: [0])
        let rolling = RollingTranscriber(transcriber: flaky, intervalMs: 250, sleep: nil)
        rolling.append(silence(seconds: 0.1))
        await #expect(throws: FlakyTranscriber.Failure.self) {
            _ = try await rolling.finish()
        }
    }

    @Test("an unprepared Parakeet: partials fail quietly, finish() surfaces notPrepared promptly, nothing loads")
    func unpreparedTranscriberDoesNotHang() async throws {
        let loads = CallCounter()
        let parakeet = ParakeetTranscriber(engine: FluidParakeetEngine(load: {
            loads.increment()
            throw LoadFailure()
        }))
        let rolling = RollingTranscriber(transcriber: parakeet, intervalMs: 250, sleep: nil)

        rolling.append(silence(seconds: 0.5))
        await rolling.tick()?.value
        rolling.append(silence(seconds: 0.5))
        await rolling.tick()?.value

        let finishing = Task { () -> Error? in
            do {
                _ = try await rolling.finish()
                return nil
            } catch {
                return error
            }
        }
        #expect(await finishes(finishing))
        #expect(await finishing.value as? SpeechModelError == .notPrepared)
        #expect(await collect(rolling.partials).isEmpty)
        #expect(loads.count == 0)
    }

    @Test("finish() called twice or concurrently decodes once and returns the same final transcript")
    func finishIsIdempotent() async throws {
        let gate = Gate()
        let fake = FakeTranscriber(gate: gate)
        let rolling = manual(fake)
        rolling.append(silence(seconds: 0.2))

        let first = Task { try await rolling.finish() }
        let second = Task { try await rolling.finish() }
        #expect(await eventually { fake.snapshot.calls.count == 1 })
        gate.open()
        let a = try await first.value
        let b = try await second.value
        let c = try await rolling.finish()

        #expect(a == Transcript(text: "w1 w2", language: "it", isFinal: true))
        #expect(b == a)
        #expect(c == a)
        #expect(fake.snapshot.calls.count == 1)
    }

    @Test("a second finish() rethrows the first one's error instead of decoding again")
    func finishCachesError() async throws {
        let flaky = FlakyTranscriber(failingCalls: [0])  // a second decode would succeed with "ok"
        let rolling = RollingTranscriber(transcriber: flaky, intervalMs: 250, sleep: nil)
        rolling.append(silence(seconds: 0.1))
        await #expect(throws: FlakyTranscriber.Failure.self) { _ = try await rolling.finish() }
        await #expect(throws: FlakyTranscriber.Failure.self) { _ = try await rolling.finish() }
    }

    @Test("a final cut by a restart of the recogniser is read by the new one, once")
    func finishAfterRestart() async throws {
        let once = CutTranscriber(cuts: 1)
        let rolling = RollingTranscriber(transcriber: once, intervalMs: 250, sleep: nil)
        rolling.append(silence(seconds: 0.1))
        #expect(try await rolling.finish().text == "ok")

        let always = CutTranscriber(cuts: 9)
        let again = RollingTranscriber(transcriber: always, intervalMs: 250, sleep: nil)
        again.append(silence(seconds: 0.1))
        await #expect(throws: SpeechModelError.replaced) { _ = try await again.finish() }
        #expect(always.calls.count == 2)
    }

    @Test("a final nobody waits for any more is not read again")
    func givenUp() async throws {
        let gate = Gate()
        let cut = CutTranscriber(cuts: 9, gate: gate)
        let rolling = RollingTranscriber(transcriber: cut, intervalMs: 250, sleep: nil)
        rolling.append(silence(seconds: 0.1))
        let finishing = Task { try await rolling.finish() }
        #expect(await eventually { cut.calls.count == 1 })
        rolling.giveUp()
        gate.open()
        await #expect(throws: SpeechModelError.replaced) { _ = try await finishing.value }
        #expect(cut.calls.count == 1)
    }

    @Test("the public initializer drives partials from its own timer")
    func timerDrivesPartials() async throws {
        let fake = FakeTranscriber()
        let rolling = RollingTranscriber(transcriber: fake, intervalMs: 10)
        let firstPartial = Task { () -> Transcript? in
            var iterator = rolling.partials.makeAsyncIterator()
            return await iterator.next()
        }
        // Safety net: if the timer never fires, finish() ends the stream and the test fails instead of hanging.
        let safetyNet = Task {
            try await Task.sleep(for: .seconds(5))
            _ = try? await rolling.finish()
        }

        rolling.append(silence(seconds: 0.1))
        let partial = await firstPartial.value
        safetyNet.cancel()

        #expect(partial == Transcript(text: "w1", language: "it", isFinal: false))
        _ = try await rolling.finish()
    }

    @Test("An engine that knows partials from finals is told which is which: only the last decode is a final")
    func partialsAreAskedAsPartials() async throws {
        let engine = ScriptedTranscriber("apri safari")
        let rolling = RollingTranscriber(transcriber: engine, intervalMs: 250, sleep: nil)
        rolling.append(silence(seconds: 0.5))
        await rolling.tick()?.value
        #expect(engine.partials == 1)
        #expect(engine.finals == 0)
        #expect(try await rolling.finish().text == "apri safari")
        #expect(engine.finals == 1)
        #expect(await collect(rolling.partials) == [Transcript(text: "apri safari", language: nil, isFinal: false)])
    }
}

/// Fails the calls whose zero-based index is in `failingCalls`, otherwise returns "ok".
final class FlakyTranscriber: SpeechTranscribing, Sendable {
    struct Failure: Error {}
    private let failingCalls: Set<Int>
    private let counter = Counter()

    init(failingCalls: Set<Int>) { self.failingCalls = failingCalls }

    func prepare() async throws {}

    func transcribe(samples: [Float]) async throws -> Transcript {
        let index = counter.next()
        if failingCalls.contains(index) { throw Failure() }
        return Transcript(text: "ok", language: nil, isFinal: true)
    }
}

final class Counter: Sendable {
    private let value = Mutex(0)
    func next() -> Int {
        value.withLock { value in
            defer { value += 1 }
            return value
        }
    }
}

/// Its first `cuts` decodes are cut by a restart, once `gate` opens.
private struct CutTranscriber: SpeechTranscribing {
    let cuts: Int
    var gate: Gate?
    let calls = CallCounter()

    func prepare() async throws {}
    func transcribe(samples: [Float]) async throws -> Transcript {
        calls.increment()
        let number = calls.count
        await gate?.wait()
        if number <= cuts { throw SpeechModelError.replaced }
        return Transcript(text: "ok", language: nil, isFinal: false)
    }
}
