// The API key: read once, at the first request that needs it (never while building, `LazyKeyTests`), lives
// only in the client, never shows up anywhere else.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

@Suite("API key handling")
struct SecretsTests {
    static let sentinel = "sk-ant-api03-SENTINEL-7f3a9c-DO-NOT-LEAK-QX"

    @Test("The key value never appears in any SessionEvent, journal line or error text")
    func keyNeverLeaks() async throws {
        let secrets = FakeSecrets(value: Self.sentinel)
        // The server echoes the key back in its error body, as some proxies do.
        let http = FakeHTTP(
            status: 401,
            body: #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key \#(Self.sentinel)"}}"#
        )
        let meter = CostMeter()
        let services = LiveComposition.modelServices(secrets: secrets, http: http, costMeter: meter)
        #expect(services.keyStatus == .present)
        let executor = try #require(services.executor)

        let harness = Harness(mode: .dryRun, executor: executor, gate: services.gate, costMeter: meter)
        await harness.run(Sample.modelUtterance)   // executor → 401
        await harness.run("clicca Avanti")          // decider → 401 → confirm (dry-run note)

        // The key did reach the API, in its header only.
        #expect(http.sent.count >= 2)
        #expect(http.sent.allSatisfy { $0.value(forHTTPHeaderField: "x-api-key") == Self.sentinel })
        #expect(http.sent.allSatisfy { !(String(data: $0.httpBody ?? Data(), encoding: .utf8) ?? "").contains(Self.sentinel) })

        // And nowhere else.
        let eventText = harness.events.all.map { String(describing: $0) + SessionEventText.line(for: $0, mode: .dryRun) }.joined(separator: "\n")
        #expect(!eventText.contains(Self.sentinel))
        #expect(!eventText.contains("SENTINEL"))
        let encoder = JSONEncoder()
        for record in harness.journal.records {
            let line = String(data: try encoder.encode(record), encoding: .utf8) ?? ""
            #expect(!line.contains("SENTINEL"))
        }
        #expect(harness.events.failures.contains { $0.contains("non accetta la tua chiave API") })
        #expect(harness.events.failures.allSatisfy { !$0.contains("SENTINEL") })
        // Error descriptions that could end up in a message.
        #expect(!Messages.model(ClaudeError.transport("bad \(Self.sentinel)")).contains("SENTINEL"))
        #expect(!Messages.describe(FakeError(message: "key=\(Self.sentinel)")).contains("SENTINEL"))
    }

    @Test("With a key, talk has its responder: wired into the session, on the shared transport, its text free of the key")
    func talkResponder() async throws {
        let http = FakeHTTP(status: 401, body: #"{"type":"error","error":{"type":"authentication_error","message":"\#(Self.sentinel)"}}"#)
        let services = LiveComposition.modelServices(secrets: FakeSecrets(value: Self.sentinel), http: http, costMeter: CostMeter())
        let harness = Harness(mode: .act)
        var dependencies = harness.session.deps
        LiveComposition.applyModelServices(services, to: &dependencies)
        let responder = try #require(dependencies.conversationResponder)

        let talking = Harness(mode: .act, responder: responder)
        await talking.run("OnlySky, come stai?")
        #expect(!http.sent.isEmpty)
        #expect(talking.journal.records.first?.route == "conversation")
        #expect(!talking.events.all.map { String(describing: $0) }.joined().contains("SENTINEL"))
        #expect(talking.journal.records.first?.error?.contains("SENTINEL") == false)
        #expect(talking.actor.performed.isEmpty)
    }

    @Test("The key is read once, at the first request, however many turns run (unless the API rejects it: SpendFlushTests)")
    func keyReadOnce() async {
        let secrets = FakeSecrets(value: Self.sentinel)
        let http = FakeHTTP(status: 500, body: "{}")
        let services = LiveComposition.modelServices(secrets: secrets, http: http, costMeter: CostMeter())
        #expect(secrets.readCount == 0)
        let harness = Harness(mode: .dryRun, executor: services.executor, gate: services.gate)
        await harness.run(Sample.modelUtterance)
        await harness.run(Sample.modelUtterance)

        #expect(secrets.readCount == 1)
        #expect(http.sent.count == 2)
    }

    @Test("No key: no executor, a gate without decider, and the secret store is never read")
    func noKey() async {
        let secrets = FakeSecrets(value: nil)
        let http = FakeHTTP(status: 200, body: "")
        let services = LiveComposition.modelServices(secrets: secrets, http: http, costMeter: CostMeter())

        #expect(services.keyStatus == .absent)
        #expect(services.executor == nil)
        #expect(services.client == nil)
        #expect(services.conversationResponder == nil)
        #expect(secrets.readCount == 0)

        // Without a decider the gate allows a plain press without asking anything.
        let verdict = await services.gate.evaluate(
            .press(1), target: Sample.snapshot().element(1),
            context: GateContext(utterance: "x", appName: Sample.appName, bundleID: Sample.bundleID)
        )
        #expect(verdict == .allow)
        #expect(http.sent.isEmpty)
    }

    @Test("A blank stored key counts as absent: found at the first request, which says the key is missing and sends nothing")
    func blankKey() async {
        let secrets = FakeSecrets(value: "  \n")
        let http = FakeHTTP(status: 200, body: "")
        let services = LiveComposition.modelServices(secrets: secrets, http: http, costMeter: CostMeter())
        // Presence only while building: the item exists.
        #expect(services.keyStatus == .present)
        #expect(secrets.readCount == 0)
        let harness = Harness(mode: .dryRun, models: services)
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.failures == [Messages.missingKey])
        #expect(http.sent.isEmpty)
        #expect(secrets.readCount == 1)
    }
}
