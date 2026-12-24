import Foundation
import Testing
@testable import OnlySkyPlatform

@Suite("Claude Code stream-json parser")
struct ClaudeStreamParserTests {
    private func parse(_ lines: [String]) -> [BackgroundTaskUpdate] {
        lines.flatMap { ClaudeStreamParser.updates(for: $0) }
    }

    @Test("assistant text → progress (first line, short); tool use → progress naming the tool")
    func progress() {
        let updates = parse([
            StreamLine.assistantText("Cerco i file Markdown.\nPoi li riassumo."),
            StreamLine.assistantToolUse("Grep"),
        ])
        #expect(updates == [.init(kind: .progress, text: "Cerco i file Markdown."), .init(kind: .progress, text: "Uso lo strumento Grep")])
    }

    @Test("long progress text is cut to 140 characters")
    func shortProgress() throws {
        let update = try #require(parse([StreamLine.assistantText(String(repeating: "a", count: 500))]).first)
        #expect(update.text.count <= 140)
        #expect(update.text.hasSuffix("…"))
    }

    @Test("init naming an API key as the credential source → a progress update carrying it (the session warns)", arguments: [
        "ANTHROPIC_API_KEY", "apiKeyHelper", "/login managed key",
    ])
    func apiKeySource(source: String) throws {
        let line = #"{"type":"system","subtype":"init","session_id":"s1","apiKeySource":"\#(source)","tools":[],"model":"claude-sonnet-5-5"}"#
        let updates = parse([line])
        try #require(updates.count == 1)
        #expect(updates[0].kind == .progress)
        #expect(updates[0].apiKeySource == source)
        #expect(updates[0].text.contains("chiave API"))
        #expect(updates[0].text.contains(source))
    }

    @Test("init with apiKeySource none (claude.ai login), or without the field, produces nothing")
    func noApiKeySource() {
        #expect(parse([#"{"type":"system","subtype":"init","session_id":"s1","apiKeySource":"none","tools":[]}"#]).isEmpty)
        #expect(parse([StreamLine.initEvent]).isEmpty)
    }

    @Test("a hostile apiKeySource value is flattened and bounded")
    func hostileApiKeySource() throws {
        let value = "x\n" + String(repeating: "y", count: 200)
        let encoded = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
        let updates = parse([#"{"type":"system","subtype":"init","apiKeySource":\#(encoded)}"#])
        try #require(updates.count == 1)
        let source = try #require(updates[0].apiKeySource)
        #expect(source.count <= 40)
        #expect(!source.contains("\n"))
    }

    @Test("error_max_budget_usd → failed, saying the task's spending limit was reached")
    func budgetExceeded() throws {
        let updates = parse([StreamLine.errorResult("error_max_budget_usd", errors: [])])
        try #require(updates.count == 1)
        #expect(updates[0].kind == .failed)
        #expect(updates[0].text.contains("limite di spesa"))
    }

    @Test("subagent messages, tool results, init and unknown events produce nothing")
    func ignored() {
        #expect(parse([
            StreamLine.initEvent,
            StreamLine.assistantText("dentro un sottoagente", parent: "t1"),
            StreamLine.toolResult,
            #"{"type":"stream_event","event":{}}"#,
            #"{"type":"system","subtype":"compact_boundary"}"#,
        ]).isEmpty)
    }

    @Test("malformed lines are skipped", arguments: [
        "", "not json", "{", "[1,2,3]", "null", "42", #"{"type":5}"#, #"{"type":"assistant"}"#,
        #"{"type":"assistant","message":{"content":"text"}}"#, #"{"type":"result"}"#,
    ])
    func malformed(line: String) {
        #expect(ClaudeStreamParser.updates(for: line).isEmpty)
    }

    @Test("api_retry → progress")
    func retry() {
        #expect(parse([StreamLine.apiRetry]).map(\.kind) == [.progress])
    }

    @Test("success → finished with the final result")
    func success() {
        #expect(parse([StreamLine.success("Ho creato riassunto.md con i punti principali.")])
            == [.init(kind: .finished, text: "Ho creato riassunto.md con i punti principali.")])
    }

    @Test("success with an empty result → finished with a default sentence")
    func emptySuccess() {
        #expect(parse([StreamLine.success("  ")]) == [.init(kind: .finished, text: "Attività completata.")])
    }

    @Test("is_error or an error subtype → failed, sanitized, no key-shaped text")
    func failures() throws {
        let auth = try #require(parse([StreamLine.successWithError("Invalid API key sk-ant-api03-AbCdEf_123 · Please run /login")]).first)
        #expect(auth.kind == .failed)
        #expect(!auth.text.contains("sk-ant-api03-AbCdEf_123"))
        #expect(auth.text.contains("/login"))

        let turns = try #require(parse([StreamLine.errorResult("error_max_turns", errors: ["Reached maximum number of turns (40)"])]).first)
        #expect(turns.kind == .failed)
        #expect(turns.text.contains("maximum number of turns"))

        let during = try #require(parse([StreamLine.errorResult("error_during_execution", errors: ["line one\nline two\u{7}"])]).first)
        #expect(during.kind == .failed)
        #expect(!during.text.contains("\n") && !during.text.contains("\u{7}"))
    }
}
