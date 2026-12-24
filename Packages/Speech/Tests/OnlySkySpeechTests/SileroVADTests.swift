import Testing
@testable import OnlySkySpeech

@Suite("SileroVAD (fake engine)")
struct SileroVADTests {
    private let frame = SileroVAD.frameSamples

    @Test("the model frame is 4096 samples (256 ms at 16 kHz)")
    func frameSize() {
        #expect(SileroVAD.frameSamples == 4_096)
    }

    @Test("buffers small chunks until a full frame, then runs the model once per frame")
    func buffersToFrames() async throws {
        let engine = FakeVoiceActivityEngine(probabilities: [0.9])
        let vad = SileroVAD(engine: engine)

        // 40 ms chunks (640 samples): six chunks are 3840 samples, not yet a frame.
        for index in 0..<6 {
            let probability = try await vad.speechProbability([Float](repeating: Float(index), count: 640))
            #expect(probability == 0)
        }
        #expect(engine.frames.isEmpty)

        // The seventh chunk completes the first frame (4480 ≥ 4096); 384 samples stay buffered.
        let probability = try await vad.speechProbability([Float](repeating: 6, count: 640))
        #expect(probability == 0.9)
        #expect(engine.frames.count == 1)
        #expect(engine.frames[0].count == frame)
        #expect(engine.frames[0].first == 0)
        #expect(engine.frames[0].last == 6)
    }

    @Test("a large chunk runs every complete frame in order and returns the last probability")
    func largeChunk() async throws {
        let engine = FakeVoiceActivityEngine(probabilities: [0.1, 0.2, 0.7])
        let vad = SileroVAD(engine: engine)

        var chunk: [Float] = []
        for index in 0..<3 { chunk += [Float](repeating: Float(index), count: frame) }
        chunk += [Float](repeating: 9, count: 100)

        let probability = try await vad.speechProbability(chunk)
        #expect(probability == 0.7)
        #expect(engine.frames.map { $0[0] } == [0, 1, 2])

        // The 100 leftover samples are the start of the next frame.
        let next = try await vad.speechProbability([Float](repeating: 3, count: frame - 100))
        #expect(next == 0.7)  // the fake repeats its last value
        #expect(engine.frames.count == 4)
        #expect(engine.frames[3].first == 9)
        #expect(engine.frames[3].last == 3)
    }

    @Test("concurrent calls are serialized: the stateful model sees frames in call order, one at a time")
    func serializesConcurrentCalls() async throws {
        let engine = FakeVoiceActivityEngine(probabilities: [0.5])
        let vad = SileroVAD(engine: engine)
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<20 {
                group.addTask { _ = try? await vad.speechProbability([Float](repeating: Float(index), count: frame)) }
            }
        }
        #expect(engine.frames.count == 20)
        #expect(engine.maxInFlight == 1)
        // Every frame is homogeneous: chunks were never interleaved inside a frame.
        #expect(engine.frames.allSatisfy { frame in frame.allSatisfy { $0 == frame[0] } })
    }

    @Test("reset drops buffered audio and the model state")
    func reset() async throws {
        let engine = FakeVoiceActivityEngine(probabilities: [0.8])
        let vad = SileroVAD(engine: engine)
        _ = try await vad.speechProbability([Float](repeating: 1, count: frame + 10))
        await vad.reset()
        #expect(engine.resets == 1)

        // After reset the 10 leftover samples are gone and the last probability is back to 0.
        let probability = try await vad.speechProbability([Float](repeating: 2, count: frame - 10))
        #expect(probability == 0)
        #expect(engine.frames.count == 1)
    }

    @Test("before prepare(), a complete frame throws notPrepared and never invokes the model load")
    func unpreparedNeverLoads() async throws {
        let loads = CallCounter()
        let vad = SileroVAD(engine: FluidSileroEngine(load: {
            loads.increment()
            throw LoadFailure()
        }))

        await #expect(throws: SpeechModelError.notPrepared) {
            _ = try await vad.speechProbability([Float](repeating: 0, count: frame))
        }
        #expect(loads.count == 0)
        #expect(!vad.isPrepared)
    }

    @Test("prepare forwards to the engine")
    func prepareForwards() async throws {
        let engine = FakeVoiceActivityEngine(probabilities: [0])
        let vad = SileroVAD(engine: engine)
        try await vad.prepare()
        #expect(engine.prepareCount == 1)
    }
}
