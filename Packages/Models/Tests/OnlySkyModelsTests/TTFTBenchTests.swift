import Foundation
import Testing
@testable import OnlySkyModels

@Suite("Time-to-first-token bench")
struct TTFTBenchTests {
    @Test("p50/p95 from an injected clock, one sequential request per sample")
    func percentiles() async throws {
        let http = FakeHTTP(.sse(SSE.textResponse(["press #1"])))
        // Each sample reads the clock at request start and at the first text delta.
        // TTFTs: 100, 200, …, 1000 ms.
        var ticks: [Double] = []
        for i in 1...10 {
            let start = Double(i) * 10_000
            ticks += [start, start + Double(i) * 100]
        }
        let clock = ScriptedClock(milliseconds: ticks)
        let bench = TTFTBench(client: makeClient(http), now: { clock.now() })
        let result = try await bench.run(model: "claude-haiku-5-5", samples: 10)
        #expect(result.p50 == 500)
        #expect(result.p95 == 1000)
        #expect(http.requests.count == 10)
    }

    @Test("every sample sends the same cached ~1k-token prefix, a short user turn and max_tokens 16")
    func requestShape() async throws {
        let http = FakeHTTP(.sse(SSE.textResponse(["ok"])))
        let clock = ScriptedClock(milliseconds: [0, 1, 2, 3, 4, 5])
        _ = try await TTFTBench(client: makeClient(http), now: { clock.now() }).run(model: "claude-sonnet-5-5", samples: 3)
        let bodies = try http.requests.map { try bodyJSON($0) }
        #expect(bodies.count == 3)
        for body in bodies {
            #expect(body["model"] as? String == "claude-sonnet-5-5")
            #expect(body["max_tokens"] as? Int == 16)
            #expect(body["stream"] as? Bool == true)
            #expect((body["output_config"] as? [String: Any])?["effort"] as? String == "low")
            let system = try #require(body["system"] as? [[String: Any]])
            #expect((system.last?["cache_control"] as? [String: Any])?["type"] as? String == "ephemeral")
        }
        let prefixes = http.requests.map { request -> String in
            let body = try? bodyJSON(request)
            let system = body?["system"] as? [[String: Any]] ?? []
            return system.compactMap { $0["text"] as? String }.joined()
        }
        #expect(Set(prefixes).count == 1)
        // ~1k tokens: 3,000–6,000 characters of English prompt text.
        #expect((3_000...6_000).contains(prefixes[0].count))
    }

    @Test("a model that always thinks gets room to think before its first word", arguments: ["claude-sonnet-5-6", "claude-opus-5-6"])
    func alwaysThinking(model: String) async throws {
        let http = FakeHTTP(.sse(SSE.textResponse(["ok"])))
        _ = try await TTFTBench(client: makeClient(http), now: { 0 }).run(model: model, samples: 1)
        let body = try bodyJSON(try #require(http.requests.first))
        #expect(body["thinking"] == nil)
        #expect((body["output_config"] as? [String: Any])?["effort"] as? String == "low")
        #expect(body["max_tokens"] as? Int == 1_024)
    }

    @Test("a sample with no text throws instead of reporting a bogus time")
    func noText() async {
        let empty = SSE.messageStart() + SSE.messageDelta(stop: "max_tokens", output: 16) + SSE.messageStop
        let bench = TTFTBench(client: makeClient(FakeHTTP(.sse(empty))), now: { 0 })
        await #expect(throws: TTFTBenchError.noTextReceived) { _ = try await bench.run(model: "claude-haiku-5-5", samples: 2) }
    }

    @Test("zero samples is rejected")
    func zeroSamples() async {
        let bench = TTFTBench(client: makeClient(FakeHTTP(.sse(SSE.textResponse(["x"])))), now: { 0 })
        await #expect(throws: TTFTBenchError.invalidSampleCount) { _ = try await bench.run(model: "claude-haiku-5-5", samples: 0) }
    }

    @Test("errors from the client propagate")
    func clientError() async {
        let bench = TTFTBench(client: makeClient(FakeHTTP(.error(status: 401))), now: { 0 })
        await #expect(throws: ClaudeError.unauthorized) { _ = try await bench.run(model: "claude-haiku-5-5", samples: 1) }
    }

    @Test("nearest-rank percentiles")
    func nearestRank() {
        #expect(TTFTBench.percentile([42], 0.95) == 42)
        #expect(TTFTBench.percentile([1, 2, 3, 4], 0.5) == 2)
        #expect(TTFTBench.percentile([1, 2, 3, 4], 0.95) == 4)
    }
}
