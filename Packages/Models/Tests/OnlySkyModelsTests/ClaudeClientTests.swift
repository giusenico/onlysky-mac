import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

@Suite("Claude client")
struct ClaudeClientTests {
    private let simpleRequest = MessageRequest(
        model: "claude-haiku-5-5",
        maxTokens: 16,
        messages: [.user("hi")]
    )

    // MARK: Streaming

    @Test("text deltas, usage and stop reason come out in order; usage is reported")
    func happyPath() async throws {
        let http = FakeHTTP(.sse(SSE.textResponse(["Hel", "lo"], input: 30, cacheRead: 900, cacheWrite: 0, output: 5)))
        let recorder = UsageRecorder()
        let events = try await collect(makeClient(http, usage: recorder).stream(simpleRequest))
        let usage = Usage(model: "claude-haiku-5-5", inputTokens: 30, cacheReadTokens: 900, cacheWriteTokens: 0, outputTokens: 5)
        #expect(events == [.textDelta("Hel"), .textDelta("lo"), .usage(usage), .stop(reason: "end_turn")])
        #expect(recorder.usages == [usage])
    }

    @Test("how much was written to the cache for an hour is told apart, also when the last count does not say it again")
    func hourWrites() async throws {
        let counts = #"{"input_tokens":30,"cache_creation_input_tokens":800,"cache_read_input_tokens":0,"output_tokens":5}"#
        let body = SSE.messageStart(model: "claude-sonnet-5-6", input: 30, cacheWrite: 800, cacheWriteHour: 600) + SSE.textBlockStart() + SSE.textDelta("ecco") + SSE.blockStop()
            + SSE.event("message_delta", #"{"type":"message_delta","delta":{"stop_reason":"end_turn","stop_sequence":null},"usage":\#(counts)}"#) + SSE.messageStop
        let events = try await collect(makeClient(FakeHTTP(.sse(body))).stream(MessageRequest(model: "claude-sonnet-5-6", maxTokens: 1, messages: [.user("x")])))
        #expect(events.contains(.usage(Usage(
            model: "claude-sonnet-5-6", inputTokens: 30, cacheReadTokens: 0, cacheWriteTokens: 800, cacheWriteHourTokens: 600, outputTokens: 5
        ))))
    }

    @Test("an SSE event split across three chunks yields exactly one textDelta")
    func splitEventYieldsOneDelta() async throws {
        let stream = SSE.messageStart() + SSE.textBlockStart()
        let delta = SSE.textDelta("ello frien")
        let tail = SSE.blockStop() + SSE.messageDelta(output: 3) + SSE.messageStop
        let deltaParts = Data(delta.utf8).split(into: 3).map { String(decoding: $0, as: UTF8.self) }
        #expect(deltaParts.count == 3)
        let http = FakeHTTP(.sse(chunks: [stream] + deltaParts + [tail]))
        let events = try await collect(makeClient(http).stream(simpleRequest))
        let deltas = events.filter { if case .textDelta = $0 { true } else { false } }
        #expect(deltas == [.textDelta("ello frien")])
    }

    @Test("a stream that ends before message_stop throws malformedStream")
    func truncatedStream() async {
        let partial = SSE.messageStart() + SSE.textBlockStart() + SSE.textDelta("press #1\n")
        let http = FakeHTTP(.sse(partial))
        let (events, error) = await collectResult(makeClient(http).stream(simpleRequest))
        #expect(events == [.textDelta("press #1\n")])
        #expect(error as? ClaudeError == .malformedStream)
    }

    @Test("a connection that drops mid-stream throws transport")
    func droppedConnection() async {
        var response = FakeResponse.sse(SSE.messageStart() + SSE.textBlockStart() + SSE.textDelta("pr"))
        response.endError = URLError(.networkConnectionLost)
        let (events, error) = await collectResult(makeClient(FakeHTTP(response)).stream(simpleRequest))
        #expect(events == [.textDelta("pr")])
        guard case .transport = error as? ClaudeError else {
            Issue.record("expected .transport, got \(String(describing: error))")
            return
        }
    }

    @Test("no response at all (offline) throws transport")
    func offline() async {
        var response = FakeResponse()
        response.sendError = URLError(.notConnectedToInternet)
        let (_, error) = await collectResult(makeClient(FakeHTTP(response)).stream(simpleRequest))
        guard case .transport = error as? ClaudeError else {
            Issue.record("expected .transport, got \(String(describing: error))")
            return
        }
    }

    @Test("usage known at the time of an interruption is still reported (spend is never under-counted)")
    func partialUsageReported() async {
        let partial = SSE.messageStart(input: 40, cacheRead: 600) + SSE.textBlockStart() + SSE.textDelta("x")
        let recorder = UsageRecorder()
        _ = await collectResult(makeClient(FakeHTTP(.sse(partial)), usage: recorder).stream(simpleRequest))
        #expect(recorder.usages == [
            Usage(model: "claude-haiku-5-5", inputTokens: 40, cacheReadTokens: 600, cacheWriteTokens: 0, outputTokens: 1),
        ])
    }

    @Test("tool_use blocks are assembled from input_json_delta parts")
    func toolUseAssembled() async throws {
        let text = SSE.messageStart()
            + SSE.toolUseStart(id: "toolu_1", name: "computer", index: 0)
            + SSE.inputJSONDelta("", index: 0)
            + SSE.inputJSONDelta("{\"action\":", index: 0)
            + SSE.inputJSONDelta(" \"screenshot\"}", index: 0)
            + SSE.blockStop(index: 0)
            + SSE.messageDelta(stop: "tool_use", output: 12)
            + SSE.messageStop
        let events = try await collect(makeClient(FakeHTTP(.sse(text))).stream(simpleRequest))
        #expect(events.first == .toolUse(id: "toolu_1", name: "computer", inputJSON: "{\"action\": \"screenshot\"}"))
        #expect(events.last == .stop(reason: "tool_use"))
    }

    @Test("thinking blocks, pings and unknown event types are ignored")
    func unknownEventsIgnored() async throws {
        let text = SSE.messageStart()
            + SSE.event("future_event", #"{"type":"future_event","whatever":[1,2"#)
            + SSE.thinkingBlockStart(index: 0)
            + SSE.thinkingDelta(index: 0)
            + SSE.blockStop(index: 0)
            + SSE.textBlockStart(index: 1)
            + SSE.ping
            + SSE.textDelta("done", index: 1)
            + SSE.blockStop(index: 1)
            + SSE.messageDelta(output: 4)
            + SSE.messageStop
        let events = try await collect(makeClient(FakeHTTP(.sse(text))).stream(simpleRequest))
        #expect(events.first == .textDelta("done"))
        #expect(events.count == 3)
    }

    @Test("invalid JSON in a known event throws malformedStream")
    func invalidJSON() async {
        let text = SSE.messageStart() + SSE.event("content_block_delta", "{not json") + SSE.messageStop
        let (_, error) = await collectResult(makeClient(FakeHTTP(.sse(text))).stream(simpleRequest))
        #expect(error as? ClaudeError == .malformedStream)
    }

    @Test("an overloaded error event mid-stream throws overloaded")
    func midStreamOverloaded() async {
        let text = SSE.messageStart() + SSE.error(type: "overloaded_error", message: "Overloaded")
        let (_, error) = await collectResult(makeClient(FakeHTTP(.sse(text))).stream(simpleRequest))
        #expect(error as? ClaudeError == .overloaded)
    }

    // MARK: HTTP status mapping

    @Test("401 → unauthorized")
    func unauthorized() async {
        let body = #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#
        let (_, error) = await collectResult(makeClient(FakeHTTP(.error(status: 401, body: body))).stream(simpleRequest))
        #expect(error as? ClaudeError == .unauthorized)
    }

    @Test("429 with retry-after: 3 → rateLimited(3)")
    func rateLimitedWithRetryAfter() async {
        let response = FakeResponse.error(status: 429, headers: ["retry-after": "3"], body: #"{"type":"error","error":{"type":"rate_limit_error","message":"slow down"}}"#)
        let (_, error) = await collectResult(makeClient(FakeHTTP(response)).stream(simpleRequest))
        #expect(error as? ClaudeError == .rateLimited(retryAfter: 3))
    }

    @Test("429 without retry-after → rateLimited(nil)")
    func rateLimitedWithoutRetryAfter() async {
        let (_, error) = await collectResult(makeClient(FakeHTTP(.error(status: 429))).stream(simpleRequest))
        #expect(error as? ClaudeError == .rateLimited(retryAfter: nil))
    }

    @Test("529, or 503 with overloaded_error → overloaded")
    func overloaded() async {
        let (_, e529) = await collectResult(makeClient(FakeHTTP(.error(status: 529))).stream(simpleRequest))
        #expect(e529 as? ClaudeError == .overloaded)
        let body = #"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#
        let (_, e503) = await collectResult(makeClient(FakeHTTP(.error(status: 503, body: body))).stream(simpleRequest))
        #expect(e503 as? ClaudeError == .overloaded)
    }

    @Test("other statuses with a body that is not the API's error JSON → http(status)", arguments: ["", "<html>Bad Gateway</html>", #"{"error":"x"}"#])
    func otherStatus(body: String) async {
        let (_, error) = await collectResult(makeClient(FakeHTTP(.error(status: 400, body: body))).stream(simpleRequest))
        #expect(error as? ClaudeError == .http(400))
    }

    @Test("other statuses with the API's error JSON → api(status, type, message): the detail is kept")
    func apiErrorDetail() async {
        let body = #"{"type":"error","error":{"type":"invalid_request_error","message":"messages.2.content.0: bad tool_result"}}"#
        let (_, error) = await collectResult(makeClient(FakeHTTP(.error(status: 400, body: body))).stream(simpleRequest))
        #expect(error as? ClaudeError == .api(status: 400, type: "invalid_request_error", message: "messages.2.content.0: bad tool_result"))
        let (_, forbidden) = await collectResult(makeClient(FakeHTTP(.error(status: 403, body:
            #"{"type":"error","error":{"type":"permission_error","message":"no"}}"#))).stream(simpleRequest))
        #expect(forbidden as? ClaudeError == .api(status: 403, type: "permission_error", message: "no"))
        #expect(ClaudeError.api(status: 400, type: "invalid_request_error", message: "bad").description
            == "Claude API error (HTTP 400, invalid_request_error): bad")
    }

    @Test("the API's message is scrubbed of keys, has no control characters and is clipped to 300 characters")
    func apiErrorScrubbed() async throws {
        let long = String(repeating: "x", count: 500)
        let message = "key \(testKey) and sk-ant-api03-AbC_123-xyz\nline\u{07}two \(long)"
        let encoded = String(decoding: try JSONEncoder().encode(message), as: UTF8.self)
        let body = #"{"type":"error","error":{"type":"invalid_request_error","message":\#(encoded)}}"#
        let (_, error) = await collectResult(makeClient(FakeHTTP(.error(status: 400, body: body))).stream(simpleRequest))
        guard case .api(let status, let type, let text) = error as? ClaudeError else {
            Issue.record("expected api, got \(String(describing: error))")
            return
        }
        #expect(status == 400)
        #expect(type == "invalid_request_error")
        #expect(text.count <= 300)
        #expect(!text.contains(testKey))
        #expect(!text.contains("sk-ant-"))
        #expect(text.contains(Scrubber.redacted))
        #expect(text.hasPrefix("key [redacted] and [redacted] line two "))
        #expect(!text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) })
    }

    @Test("an invalid_request_error event mid-stream → api(400, type, message)")
    func midStreamInvalidRequest() async {
        let text = SSE.messageStart() + SSE.error(type: "invalid_request_error", message: "bad block")
        let (_, error) = await collectResult(makeClient(FakeHTTP(.sse(text))).stream(simpleRequest))
        #expect(error as? ClaudeError == .api(status: 400, type: "invalid_request_error", message: "bad block"))
    }

    @Test("no automatic retries: one failed request, one network call")
    func noRetries() async {
        let http = FakeHTTP(.error(status: 529))
        _ = await collectResult(makeClient(http).stream(simpleRequest))
        #expect(http.requests.count == 1)
    }

    // MARK: Key handling

    @Test("missing key → missingKey before any network activity", arguments: [nil, "", "   "] as [String?])
    func missingKey(key: String?) async {
        let http = FakeHTTP(.sse(SSE.textResponse(["x"])))
        let (_, error) = await collectResult(makeClient(http, key: key).stream(simpleRequest))
        #expect(error as? ClaudeError == .missingKey)
        #expect(http.requests.isEmpty)
    }

    @Test("a throwing key provider → missingKey, no network activity")
    func throwingKeyProvider() async {
        struct KeychainDown: Error {}
        let http = FakeHTTP(.sse(SSE.textResponse(["x"])))
        let client = ClaudeClient(keyProvider: { throw KeychainDown() }, http: http)
        let (_, error) = await collectResult(client.stream(simpleRequest))
        #expect(error as? ClaudeError == .missingKey)
        #expect(http.requests.isEmpty)
    }

    @Test("the key provider is asked on every request")
    func keyAskedEveryTime() async throws {
        let counter = UsageRecorder() // reused as a thread-safe counter
        let http = FakeHTTP(.sse(SSE.textResponse(["x"])))
        let client = ClaudeClient(keyProvider: {
            counter.record(Usage(model: "", inputTokens: 0, cacheReadTokens: 0, cacheWriteTokens: 0, outputTokens: 0))
            return testKey
        }, http: http)
        _ = try await collect(client.stream(simpleRequest))
        _ = try await collect(client.stream(simpleRequest))
        #expect(counter.usages.count == 2)
    }

    @Test("the key is sent trimmed of surrounding whitespace and newlines", arguments: ["test-key\n", "  test-key\t", "\r\ntest-key\r\n"])
    func keyTrimmed(raw: String) async throws {
        let http = FakeHTTP(.sse(SSE.textResponse(["x"])))
        _ = try await collect(makeClient(http, key: raw).stream(simpleRequest))
        let request = try #require(http.requests.first)
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "test-key")
    }

    @Test("request: POST to /v1/messages with documented headers; the key only in x-api-key")
    func requestShape() async throws {
        let http = FakeHTTP(.sse(SSE.textResponse(["x"])))
        _ = try await collect(makeClient(http).stream(simpleRequest))
        let request = try #require(http.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == testKey)
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        #expect(request.value(forHTTPHeaderField: "content-type") == "application/json")
        #expect(request.timeoutInterval == 30)
        #expect(!bodyString(request).contains(testKey))
        #expect(request.url?.absoluteString.contains(testKey) == false)
        let body = try bodyJSON(request)
        #expect(body["stream"] as? Bool == true)
        #expect(body["model"] as? String == "claude-haiku-5-5")
        #expect(body["max_tokens"] as? Int == 16)
    }

    @Test("stream is forced to true even if the request says false")
    func streamForced() async throws {
        var request = simpleRequest
        request.stream = false
        let http = FakeHTTP(.sse(SSE.textResponse(["x"])))
        _ = try await collect(makeClient(http).stream(request))
        #expect(try bodyJSON(try #require(http.requests.first))["stream"] as? Bool == true)
    }

    @Test("the key never appears in thrown errors or their descriptions")
    func keyNeverLeaks() async {
        struct Leaky: LocalizedError { var errorDescription: String? { "socket closed while sending test-key" } }
        var send = FakeResponse()
        send.sendError = Leaky()
        var drop = FakeResponse.sse(SSE.messageStart())
        drop.endError = NSError(domain: "x", code: 1, userInfo: [NSLocalizedDescriptionKey: "dropped test-key"])
        let streamError = FakeResponse.sse(SSE.messageStart() + SSE.error(type: "brand_new_error", message: "bad key test-key sk-ant-api03-abcDEF_123"))
        let unauthorized = FakeResponse.error(status: 401, body: #"{"type":"error","error":{"type":"authentication_error","message":"key test-key revoked"}}"#)

        for response in [send, drop, streamError, unauthorized] {
            let client = makeClient(FakeHTTP(response))
            let (_, error) = await collectResult(client.stream(simpleRequest))
            let thrown = error
            for text in [String(describing: thrown), String(reflecting: thrown), "\(String(describing: thrown?.localizedDescription))"] {
                #expect(!text.contains(testKey), "leaked in: \(text)")
                #expect(!text.contains("sk-ant-api03"), "leaked in: \(text)")
            }
            #expect(!String(reflecting: client).contains(testKey))
        }
    }

    @Test("an unknown error event type is carried as sanitized transport text")
    func unknownStreamErrorSanitized() async {
        let text = SSE.messageStart() + SSE.error(type: "brand_new_error", message: "line one\nline two test-key")
        let (_, error) = await collectResult(makeClient(FakeHTTP(.sse(text))).stream(simpleRequest))
        guard case .transport(let message) = error as? ClaudeError else {
            Issue.record("expected .transport, got \(String(describing: error))")
            return
        }
        #expect(message.contains("brand_new_error"))
        #expect(!message.contains("\n"))
        #expect(!message.contains(testKey))
    }

    // MARK: Prewarm

    @Test("prewarm opens the connection with a HEAD to the API host: no key, no body, no key lookup")
    func prewarm() async throws {
        let counter = UsageRecorder()
        let http = FakeHTTP(FakeResponse(status: 404, headers: [:]))
        let client = ClaudeClient(keyProvider: {
            counter.record(Usage(model: "", inputTokens: 0, cacheReadTokens: 0, cacheWriteTokens: 0, outputTokens: 0))
            return testKey
        }, http: http)
        await client.prewarm()
        let request = try #require(http.requests.first)
        #expect(http.requests.count == 1)
        #expect(request.httpMethod == "HEAD")
        #expect(request.url?.host == "api.anthropic.com")
        #expect(request.url?.path == "/v1/messages")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == nil)
        #expect(request.httpBody == nil)
        #expect(counter.usages.isEmpty)
    }

    @Test("prewarm swallows network errors")
    func prewarmOffline() async {
        var response = FakeResponse()
        response.sendError = URLError(.notConnectedToInternet)
        await makeClient(FakeHTTP(response)).prewarm()
    }
}
