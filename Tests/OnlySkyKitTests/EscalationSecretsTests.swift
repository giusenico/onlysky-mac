// The API key on the new paths: read from the store at the first request that needs it, at most once per
// process (until forgotten), never in events, journal or error text on the planner and background paths; the
// planner exists only when the store holds a key.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Security
import Testing
@testable import OnlySkyKit

/// A secret store whose value the test changes (key saved, removed, saved again).
final class MutableSecrets: SecretStoring, SecretPresenceChecking, @unchecked Sendable {
    private let state: Locked<(value: String?, reads: Int)>

    init(value: String?) {
        state = Locked((value, 0))
    }

    var value: String? {
        get { state.current.value }
        set { state.withLock { $0.value = newValue } }
    }

    var readCount: Int { state.current.reads }

    func contains(_ name: String) -> Bool { name == LiveComposition.apiKeyName && value != nil }

    func read(_ name: String) throws -> String? {
        state.withLock { state -> String? in
            state.reads += 1
            return name == LiveComposition.apiKeyName ? state.value : nil
        }
    }

    func write(_ name: String, value: String) throws {}
    func delete(_ name: String) throws {}
}

/// A store that says the key exists but cannot read it, failing with `error`.
final class RefusingSecrets: SecretStoring, SecretPresenceChecking, @unchecked Sendable {
    private let reads = Locked(0)
    private let error: Error
    var readCount: Int { reads.current }

    init(_ error: Error = KeychainError(operation: "lettura", status: errSecUserCanceled)) {
        self.error = error
    }

    func contains(_ name: String) -> Bool { true }

    func read(_ name: String) throws -> String? {
        reads.withLock { $0 += 1 }
        throw error
    }

    func write(_ name: String, value: String) throws {}
    func delete(_ name: String) throws {}
}

/// Serialized: these tests count reads of a store across several compositions, and one of them clears
/// the process-wide key memory (no other suite does).
@Suite("API key on the escalation paths", .serialized)
struct EscalationSecretsTests {
    static let sentinel = SecretsTests.sentinel

    @Test("The key never appears in events, journal or errors on the planner and background paths")
    func keyNeverLeaksOnEscalationPaths() async throws {
        let secrets = FakeSecrets(value: Self.sentinel)
        let http = FakeHTTP(
            status: 401,
            body: #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key \#(Self.sentinel)"}}"#
        )
        let meter = CostMeter()
        let services = LiveComposition.modelServices(secrets: secrets, http: http, costMeter: meter)
        let planner = try #require(services.planner)
        let launcher = TestLauncher()
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()), gate: services.gate,
            escalation: testEscalation(planner, runner: testRunner(launcher, tasksRoot: root)),
            costMeter: meter, capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        await harness.run(Sample.modelUtterance)                   // planner → 401
        await harness.run("in background riordina i download")      // background launch
        let process = try #require(launcher.processes.first)
        process.emit(claudeErrorLine("x-api-key \(Self.sentinel) rifiutata"))
        process.exit(1)
        // The idle that follows the background task (the planner turn's own idle came earlier): ending the
        // test before the task ends would cancel it from the session's deinit while it finishes.
        #expect(await harness.events.waitUntil { events in
            guard let background = events.lastIndex(of: .state(.background)) else { return false }
            return events[background...].contains(.state(.idle))
        })

        #expect(harness.events.failures.contains { $0.contains("non accetta la tua chiave API") })
        #expect(http.sent.count == 1)
        #expect(http.sent.allSatisfy { $0.value(forHTTPHeaderField: "x-api-key") == Self.sentinel })
        #expect(http.sent.allSatisfy { !(String(data: $0.httpBody ?? Data(), encoding: .utf8) ?? "").contains("SENTINEL") })

        let eventText = harness.events.all.map { String(describing: $0) + SessionEventText.line(for: $0, mode: .act) }.joined(separator: "\n")
        #expect(!eventText.contains("SENTINEL"))
        let encoder = JSONEncoder()
        for record in harness.journal.records {
            let line = String(data: try encoder.encode(record), encoding: .utf8) ?? ""
            #expect(!line.contains("SENTINEL"))
        }
        #expect(launcher.requests.allSatisfy { request in
            !request.arguments.joined().contains("SENTINEL") && !request.environment.values.joined().contains("SENTINEL")
                && !String(decoding: request.standardInput ?? Data(), as: UTF8.self).contains("SENTINEL")
        })
    }

    /// One addressee-judge request: the cheapest request that needs the key.
    private func ask(_ services: LiveComposition.ModelServices) async {
        _ = await services.addresseeJudge?.judge(transcript: "cerca un volo per Roma domani", recentTurns: nil)
    }

    @Test("Rebuilding the composition reads nothing; the first request reads the store once for all of them, and again after forgetCachedKey()")
    func keyReadOncePerProcess() async {
        let secrets = FakeSecrets(value: Self.sentinel)
        let http = FakeHTTP(status: 500, body: "{}")
        var built: [LiveComposition.ModelServices] = []
        for _ in 0..<3 {
            let services = LiveComposition.modelServices(secrets: secrets, http: http, costMeter: CostMeter())
            #expect(services.keyStatus == .present)
            #expect(services.planner != nil)
            built.append(services)
        }
        #expect(secrets.readCount == 0)
        for services in built { await ask(services) }
        #expect(secrets.readCount == 1)
        #expect(http.sent.count == 3)

        // `forgetCachedKey()` is `APIKeyMemory.shared.forgetAll()`, which is process-wide: called here it wiped
        // the memory of tests running in parallel (`SecretsTests.keyReadOnce` then read its key twice). The
        // same forgetting is checked on a memory of this test's own.
        let memory = APIKeyMemory()
        let own = FakeSecrets(value: Self.sentinel)
        _ = memory.lookup(LiveComposition.apiKeyName, in: own)
        _ = memory.lookup(LiveComposition.apiKeyName, in: own)
        #expect(own.readCount == 1)
        memory.forgetAll()
        #expect(memory.lookup(LiveComposition.apiKeyName, in: own) == .key(Self.sentinel))
        #expect(own.readCount == 2)
    }

    @Test("A removed key is absent at once (no stale cached key, nothing sent); saved again, it is read at the next request")
    func removedKeyIsNotCached() async {
        let secrets = MutableSecrets(value: Self.sentinel)
        let http = FakeHTTP(status: 500, body: "{}")
        let first = LiveComposition.modelServices(secrets: secrets, http: http, costMeter: CostMeter())
        await ask(first)
        #expect(secrets.readCount == 1)
        #expect(http.sent.count == 1)

        secrets.value = nil
        let removed = LiveComposition.modelServices(secrets: secrets, http: http, costMeter: CostMeter())
        #expect(removed.keyStatus == .absent)
        #expect(removed.planner == nil && removed.executor == nil && removed.client == nil)
        // The services built before the removal: presence first, so nothing is read and nothing is sent.
        await ask(first)
        #expect(secrets.readCount == 1)
        #expect(http.sent.count == 1)

        secrets.value = "sk-ant-api03-another-key"
        let saved = LiveComposition.modelServices(secrets: secrets, http: http, costMeter: CostMeter())
        #expect(saved.keyStatus == .present)
        #expect(secrets.readCount == 1)
        await ask(saved)
        #expect(secrets.readCount == 2)
        #expect(http.sent.last?.value(forHTTPHeaderField: "x-api-key") == "sk-ant-api03-another-key")
    }

    @Test("A read that found nothing (a blank key) is not remembered: nothing is sent, and a key saved later is read at the next request")
    func blankReadIsNotRemembered() async {
        let secrets = MutableSecrets(value: "   ")
        let http = FakeHTTP(status: 500, body: "{}")
        let services = LiveComposition.modelServices(secrets: secrets, http: http, costMeter: CostMeter())
        // Presence only while building: the item exists.
        #expect(services.keyStatus == .present)
        await ask(services)
        #expect(secrets.readCount == 1)
        #expect(http.sent.isEmpty)

        secrets.value = "sk-ant-api03-saved-later"
        await ask(services)
        #expect(secrets.readCount == 2)
        #expect(http.sent.count == 1)
    }

    @Test("A read the user refused (dialog cancelled, authentication failed) is not asked again, by any later composition", arguments: [
        errSecUserCanceled, errSecAuthFailed,
    ])
    func refusedReadIsRemembered(_ status: OSStatus) async {
        let secrets = RefusingSecrets(KeychainError(operation: "lettura", status: status))
        let http = FakeHTTP(status: 500, body: "{}")
        let first = LiveComposition.modelServices(secrets: secrets, http: http, costMeter: CostMeter())
        let second = LiveComposition.modelServices(secrets: secrets, http: http, costMeter: CostMeter())
        #expect(first.keyStatus == .present && second.keyStatus == .present)
        #expect(first.planner != nil)
        #expect(secrets.readCount == 0)

        let harness = Harness(mode: .dryRun, models: first)
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.failures == [Messages.keyUnreadable])
        let again = Harness(mode: .dryRun, models: second)
        await again.run(Sample.modelUtterance)
        #expect(again.events.failures == [Messages.keyUnreadable])
        #expect(secrets.readCount == 1)
        #expect(http.sent.isEmpty)
    }

    @Test("A transient failure (Keychain locked, no interaction allowed, any other error) is read again at the next request", arguments: [
        KeychainError(operation: "lettura", status: errSecInteractionNotAllowed) as any Error,
        KeychainError(operation: "lettura", status: errSecNotAvailable) as any Error,
        FakeError(message: "errore qualsiasi") as any Error,
    ])
    func transientFailureIsNotRemembered(_ error: any Error) async {
        let secrets = RefusingSecrets(error)
        let http = FakeHTTP(status: 500, body: "{}")
        let services = LiveComposition.modelServices(secrets: secrets, http: http, costMeter: CostMeter())
        #expect(secrets.readCount == 0)
        let harness = Harness(mode: .dryRun, models: services)
        await harness.run(Sample.modelUtterance)
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.failures == [Messages.keyUnreadable, Messages.keyUnreadable])
        #expect(secrets.readCount == 2)
        #expect(http.sent.isEmpty)
    }

    @Test("Model routes say why there is no model: «missing key», or «the key exists but cannot be read»")
    func modelUnavailableMessage() async {
        #expect(LiveComposition.modelUnavailableMessage(for: .absent) == Messages.missingKey)
        #expect(LiveComposition.modelUnavailableMessage(for: .present) == Messages.missingKey)
        #expect(LiveComposition.modelUnavailableMessage(for: .unreadable("OSStatus -128")) == Messages.keyUnreadable)

        let harness = Harness(mode: .act, modelUnavailableMessage: Messages.keyUnreadable)
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.routes.map(\.name) == ["executor"])
        #expect(harness.events.failures == [Messages.keyUnreadable])
    }
}
