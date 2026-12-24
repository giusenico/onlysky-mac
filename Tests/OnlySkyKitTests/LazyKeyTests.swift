// The API key is read lazily: building the model services (executor, scorer, planner, addressee judge)
// reads no secret, since the status comes from a presence check that asks for attributes only. The first
// request that needs the key reads it, once per process. A rejection (401) forgets it, and the next
// request reads it once more. An instant turn, a dry run that never calls a model, and the CLI's
// «scorri giù» never touch the store. Fake stores count their reads; no real Keychain is involved.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

/// Answers with the scripted statuses in order (the last one repeats), each with an API error body.
/// Remembers the requests.
final class ScriptedStatusHTTP: HTTPStreaming, @unchecked Sendable {
    private let statuses: [Int]
    private let requests = Locked<[URLRequest]>([])

    init(_ statuses: [Int]) {
        self.statuses = statuses
    }

    var sent: [URLRequest] { requests.current }

    func send(_ request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, Error>) {
        let index = requests.withLock { list -> Int in
            list.append(request)
            return list.count - 1
        }
        let status = statuses[min(index, statuses.count - 1)]
        let response = HTTPURLResponse(
            url: request.url!, statusCode: status, httpVersion: "HTTP/2", headerFields: ["content-type": "application/json"]
        )!
        let body = Data(#"{"type":"error","error":{"type":"api_error","message":"scripted"}}"#.utf8)
        return (response, AsyncThrowingStream { continuation in
            continuation.yield(body)
            continuation.finish()
        })
    }
}

@Suite("Lazy key")
struct LazyKeyTests {
    static let key = "sk-ant-api03-lazy-key-test"

    enum Service: String, CaseIterable, Sendable {
        case executor, planner, scorer, judge
    }

    private func services(
        _ secrets: any SecretStoring, _ http: any HTTPStreaming = FakeHTTP(status: 500, body: "{}"), meter: CostMeter = CostMeter()
    ) -> LiveComposition.ModelServices {
        LiveComposition.modelServices(secrets: secrets, http: http, costMeter: meter)
    }

    /// One request of `service`. The transport's statuses decide how each request ends; none succeeds.
    private func request(_ service: Service, on built: LiveComposition.ModelServices) async {
        switch service {
        case .executor:
            guard let executor = built.executor else {
                Issue.record("no executor")
                return
            }
            let turn = ExecutorTurn(utterance: Sample.modelUtterance, snapshot: Sample.snapshot(), recentActions: [])
            do {
                for try await _ in executor.lines(for: turn) {}
            } catch {}
        case .planner:
            let root = makeTasksRoot()
            defer { removeTasksRoot(root) }
            let harness = Harness(
                mode: .act, reader: FakeReader(PlannerSample.snapshot()),
                escalation: testEscalation(built.planner, runner: testRunner(TestLauncher(), tasksRoot: root)),
                capturer: FakeCapturer(frame: PlannerSample.frame)
            )
            await harness.run(Sample.modelUtterance)
        case .scorer:
            _ = await built.gate.evaluate(
                .press(1), target: Sample.snapshot().element(1),
                context: GateContext(utterance: "clicca Avanti", appName: Sample.appName, bundleID: Sample.bundleID)
            )
        case .judge:
            _ = await built.addresseeJudge?.judge(transcript: "cerca un volo per Roma domani", recentTurns: nil)
        }
    }

    // MARK: - Building

    @Test("Building reads no secret: every model service is there, and the status comes from presence only")
    func buildReadsNothing() {
        let secrets = FakeSecrets(value: Self.key)
        for _ in 0..<3 {
            let built = services(secrets)
            #expect(built.keyStatus == .present)
            #expect(built.client != nil && built.executor != nil && built.planner != nil && built.addresseeJudge != nil)
        }
        #expect(secrets.readCount == 0)

        let none = FakeSecrets(value: nil)
        let without = services(none)
        #expect(without.keyStatus == .absent)
        #expect(without.client == nil && without.executor == nil && without.planner == nil)
        // The judge is there without a key too: it answers unknown without a request (`noKeyJudge`).
        #expect(without.addresseeJudge != nil)
        #expect(none.readCount == 0)
    }

    @Test("No key at all: the judge answers unknown without a request, and nothing is read")
    func noKeyJudge() async throws {
        let secrets = FakeSecrets(value: nil)
        let http = FakeHTTP(status: 200, body: "")
        let judge = try #require(services(secrets, http).addresseeJudge)
        let judgement = await judge.judge(transcript: "cerca un volo per Roma domani", recentTurns: nil)
        #expect(judgement.verdict == .unknown)
        #expect(judgement.usage == nil)
        #expect(http.sent.isEmpty)
        #expect(secrets.readCount == 0)
    }

    // MARK: - Turns that need no model

    @Test("Instant turns never read the key: «scorri giù» in dry run and in act mode, with every live model service wired")
    func instantTurnReadsNothing() async {
        let secrets = FakeSecrets(value: Self.key)
        let http = FakeHTTP(status: 500, body: "{}")
        let meter = CostMeter()
        let built = services(secrets, http, meter: meter)
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        for mode in [ExecutionMode.dryRun, .act] {
            let harness = Harness(
                mode: mode, escalation: testEscalation(built.planner, runner: testRunner(TestLauncher(), tasksRoot: root)),
                costMeter: meter, models: built
            )
            await harness.run("scorri giù")
            #expect(harness.events.routes.map(\.name) == ["instant"])
            #expect(harness.events.failures.isEmpty)
        }
        #expect(secrets.readCount == 0)
        #expect(http.sent.isEmpty)
    }

    @Test("The CLI's dry run of «scorri giù», end to end through CommandLineTurn on the live model services: no secret read, no request")
    func commandLineDryRunReadsNothing() async {
        let secrets = FakeSecrets(value: Self.key)
        let http = FakeHTTP(status: 500, body: "{}")
        let meter = CostMeter()
        let built = services(secrets, http, meter: meter)
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        // As `onlysky run` composes it: the model services, the planner behind the escalation, the meter.
        let harness = Harness(
            mode: .dryRun, escalation: testEscalation(built.planner, runner: testRunner(TestLauncher(), tasksRoot: root)),
            costMeter: meter, collectsEvents: false, models: built
        )
        let lines = Locked<[String]>([])
        let (interrupts, _) = AsyncStream.makeStream(of: Void.self)
        let code = await CommandLineTurn.run("scorri giù", on: harness.session, mode: .dryRun, interrupts: interrupts) { line in
            lines.withLock { $0.append(line) }
        }
        #expect(code == 0)
        #expect(lines.current.contains("farei (Guida): scorro giù di 3"))
        #expect(secrets.readCount == 0)
        #expect(http.sent.isEmpty)
    }

    // MARK: - The first request

    @Test("The first request of any service reads the key once; later requests, of every service, read nothing more", arguments: Service.allCases)
    func firstRequestReadsOnce(_ service: Service) async {
        let secrets = FakeSecrets(value: Self.key)
        let http = FakeHTTP(status: 500, body: "{}")
        let built = services(secrets, http)
        #expect(secrets.readCount == 0)

        await request(service, on: built)
        #expect(secrets.readCount == 1)
        #expect(http.sent.count >= 1)

        for other in Service.allCases { await request(other, on: built) }
        #expect(secrets.readCount == 1)
        #expect(http.sent.count >= Service.allCases.count + 1)
        #expect(http.sent.allSatisfy { $0.value(forHTTPHeaderField: "x-api-key") == Self.key })
    }

    @Test("A rejection (401) forgets the key: the next request reads it once more, and later ones use memory again")
    func rejectionReadsAgain() async {
        let secrets = FakeSecrets(value: Self.key)
        let http = ScriptedStatusHTTP([401, 500])
        let built = services(secrets, http)
        await request(.judge, on: built)
        #expect(secrets.readCount == 1)
        await request(.judge, on: built)
        #expect(secrets.readCount == 2)
        await request(.judge, on: built)
        await request(.scorer, on: built)
        #expect(secrets.readCount == 2)
        #expect(http.sent.count == 4)
    }

    @Test("A key the Keychain refuses: nothing read while building; the first model request says it cannot be read")
    func unreadableAtFirstRequest() async {
        let secrets = RefusingSecrets()
        let http = FakeHTTP(status: 500, body: "{}")
        let built = services(secrets, http)
        #expect(built.keyStatus == .present)
        #expect(secrets.readCount == 0)
        let harness = Harness(mode: .dryRun, models: built)
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.routes.map(\.name) == ["executor"])
        #expect(harness.events.failures == [Messages.keyUnreadable])
        #expect(secrets.readCount == 1)
        #expect(http.sent.isEmpty)
    }

    @Test("No key in the store: a model route says the key is missing, and nothing is read or sent")
    func absentKeyModelRoute() async {
        let secrets = FakeSecrets(value: nil)
        let http = FakeHTTP(status: 500, body: "{}")
        let harness = Harness(mode: .dryRun, models: services(secrets, http))
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.failures == [Messages.missingKey])
        #expect(secrets.readCount == 0)
        #expect(http.sent.isEmpty)
    }
}
