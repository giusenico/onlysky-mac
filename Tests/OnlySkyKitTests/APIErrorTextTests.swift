// The API's own error text (`ClaudeError.api`) reaches the visible message and the journal
// whole, on the executor route and on the planner route; nothing shaped like a key ever does.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

@Suite("API error text")
struct APIErrorTextTests {
    static let sentinel = SecretsTests.sentinel
    /// Another key-shaped string, not the request's key: removed by shape alone.
    static let otherKey = "sk-ant-admin01-OTHERKEY-abc123"
    static let detailEnd = "FINE-DETTAGLIO"

    /// A 400 whose message is long enough that a 200-character clip would cut its end, and that echoes
    /// both the request's key and another key-shaped string.
    static var body: String {
        let padding = String(repeating: "a", count: 150)
        let message = "messages.1.content.0.text: text content blocks must be non-empty \(padding) "
            + "key \(sentinel) other \(otherKey) \(detailEnd)"
        return #"{"type":"error","error":{"type":"invalid_request_error","message":"\#(message)"}}"#
    }

    @Test("Messages maps .api to the API's status, type and message; the type alone when there is no message")
    func messagesMapping() {
        let full = ClaudeError.api(status: 400, type: "invalid_request_error", message: "max_tokens: too large")
        #expect(Messages.model(full) == "Errore dell'API di Claude (HTTP 400, invalid_request_error): max_tokens: too large")
        #expect(Messages.describe(full) == Messages.model(full))

        let bare = ClaudeError.api(status: 404, type: "not_found_error", message: "")
        #expect(Messages.model(bare) == "Errore dell'API di Claude (HTTP 404, not_found_error).")

        // A message Models already clipped to 300 characters is kept whole, and still scrubbed.
        let long = String(repeating: "b", count: ClaudeError.maxAPIMessageLength - 1) + "…"
        let mapped = Messages.model(ClaudeError.api(status: 400, type: "invalid_request_error", message: long))
        #expect(mapped.hasSuffix(long))
        #expect(!Messages.model(ClaudeError.api(status: 400, type: "x", message: "k \(Self.sentinel)")).contains("SENTINEL"))
        // The plain status keeps its old text.
        #expect(Messages.model(ClaudeError.http(502)) == "Errore dell'API di Claude (HTTP 502).")
    }

    @Test("Executor route: a 400 with the API's JSON body → visible message and journal carry type and message")
    func executorRoute() async throws {
        let http = FakeHTTP(status: 400, body: Self.body)
        let meter = CostMeter()
        let services = LiveComposition.modelServices(secrets: FakeSecrets(value: Self.sentinel), http: http, costMeter: meter)
        let executor = try #require(services.executor)
        let harness = Harness(mode: .dryRun, executor: executor, gate: services.gate, costMeter: meter)

        await harness.run(Sample.modelUtterance)

        let record = try #require(harness.journal.records.last)
        #expect(record.route == "executor")
        try Self.expectFullDetail(failures: harness.events.failures, record: record, harness: harness)
    }

    @Test("Planner route: a 400 with the API's JSON body → visible message and journal carry type and message")
    func plannerRoute() async throws {
        let http = FakeHTTP(status: 400, body: Self.body)
        let meter = CostMeter()
        let services = LiveComposition.modelServices(secrets: FakeSecrets(value: Self.sentinel), http: http, costMeter: meter)
        let planner = try #require(services.planner)
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), gate: services.gate,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: root)),
            costMeter: meter, capturer: FakeCapturer(frame: PlannerSample.frame)
        )

        await harness.run(Sample.modelUtterance)

        let record = try #require(harness.journal.records.last)
        #expect(record.route == "planner")
        #expect(http.sent.count == 1)
        try Self.expectFullDetail(failures: harness.events.failures, record: record, harness: harness)
    }

    private static func expectFullDetail(failures: [String], record: TurnRecord, harness: Harness) throws {
        let failure = try #require(failures.last)
        #expect(failure.hasPrefix("Errore dell'API di Claude (HTTP 400, invalid_request_error): messages.1.content.0.text"))
        // Not clipped at 200 characters: the end of the API's message is there.
        #expect(failure.contains(Self.detailEnd))
        #expect(record.error == failure)
        // The HUD shows a failure whole up to 400 characters.
        #expect(failure.count <= 400)

        let encoder = JSONEncoder()
        let lines = try harness.journal.records.map { String(data: try encoder.encode($0), encoding: .utf8) ?? "" }
        let eventText = harness.events.all.map { String(describing: $0) + SessionEventText.line(for: $0, mode: .act) }
        for text in lines + eventText + failures {
            #expect(!text.contains("SENTINEL"))
            #expect(!text.contains("OTHERKEY"))
            #expect(!text.contains("sk-ant-"))
        }
    }
}
