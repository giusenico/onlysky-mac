// L7: spend reaches the monthly ledger even when a turn is cancelled or usage arrives after the last turn;
// a raised cap re-arms the 80% warning; a rejected key (401) is forgotten so a replaced one is picked up;
// spend made outside a session (bench) goes through the same ledger.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

@Suite("Monthly spend: every path is recorded")
struct SpendFlushTests {
    static let december = utcDate(2026, 12, 15)

    @Test("A turn cancelled mid-action still writes its spend")
    func cancelledTurnRecords() async {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let clock = Locked(Self.december)
        let meter = CostMeter()
        let actor = FakeActor(holdUntilReleased: true)
        let harness = Harness(
            mode: .act, actor: actor, executor: SpendingExecutor(meter: meter, usd: 0.25, lines: ["press #3", "press #4"]),
            costMeter: meter, clock: clock, monthlyLedger: testLedger(directory, clock: clock)
        )
        let turn = Task { await harness.session.handle(utterance: Sample.modelUtterance) }
        await actor.entered.wait()
        harness.session.cancel()
        actor.release?.signal()
        await turn.value
        _ = await harness.events.waitForTurns(1)

        #expect(same(testLedger(directory, clock: clock).spend(capUSD: 100).spentUSD, 0.25))
    }

    @Test("Usage that arrives after the last turn (a late scorer answer) is written at stop()")
    func lateUsageFlushedAtStop() async {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let clock = Locked(Self.december)
        let meter = CostMeter()
        let harness = Harness(mode: .act, costMeter: meter, clock: clock, monthlyLedger: testLedger(directory, clock: clock))
        await harness.run("scorri giù")
        meter.record(sonnetSpend(usd: 0.40))                 // after the turn's end
        #expect(same(testLedger(directory, clock: clock).spend(capUSD: 100).spentUSD, 0))

        harness.session.stop()
        await harness.events.ended.wait()
        #expect(same(testLedger(directory, clock: clock).spend(capUSD: 100).spentUSD, 0.40))
    }

    @Test("A warning crossed at stop() is still shown (without voice)")
    func warningAtStopShown() async {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let clock = Locked(Self.december)
        let meter = CostMeter()
        let harness = Harness(mode: .act, costMeter: meter, clock: clock, monthlyLedger: testLedger(directory, clock: clock), monthlyCapUSD: 1)
        meter.record(sonnetSpend(usd: 0.90))
        harness.session.stop()
        await harness.events.ended.wait()

        #expect(harness.events.spoken.count == 1)
        #expect(harness.events.spoken.first?.contains("80%") == true)
        #expect(harness.speaker.spoken.isEmpty)
    }

    @Test("Raising the cap above the level already warned for re-arms the 80% warning")
    func raisedCapReArms() {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let ledger = testLedger(directory, clock: Locked(Self.december))
        #expect(ledger.add(0.85, capUSD: 1)?.warn == true)
        #expect(ledger.add(0.01, capUSD: 1)?.warn == false)
        #expect(ledger.add(0.01, capUSD: 2)?.warn == false)    // 0.87 < 1.60
        #expect(ledger.add(0.80, capUSD: 2)?.warn == true)     // 1.67 ≥ 1.60, cap raised above 1
        #expect(ledger.add(0.01, capUSD: 2)?.warn == false)
        #expect(ledger.add(0.01, capUSD: 1.5)?.warn == false)  // lowered: already warned above it
    }

    @Test("A file written before the warned cap existed: warned for any cap (no repeat)")
    func legacyFileNoRepeat() throws {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let ledger = testLedger(directory, clock: Locked(Self.december))
        _ = ledger.add(0.01, capUSD: 100)   // creates the folder with its permissions
        let legacy = #"{"version":1,"month":"2026-12","spentUSD":0.9,"warned":true}"#
        try Data(legacy.utf8).write(to: ledger.fileURL("2026-12"))
        #expect(ledger.add(0.80, capUSD: 2)?.warn == false)
    }

    @Test("Spend outside a session (bench): refused at the cap, added with its warning")
    func outsideSession() {
        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let ledger = testLedger(directory, clock: Locked(Self.december))
        #expect(ledger.spend(capUSD: 1).refusal == nil)
        #expect(ledger.recordOutsideSession(0.5, capUSD: 1) == nil)
        #expect(ledger.recordOutsideSession(0.35, capUSD: 1)?.contains("80%") == true)
        #expect(ledger.recordOutsideSession(0, capUSD: 1) == nil)
        #expect(ledger.recordOutsideSession(0.2, capUSD: 1) == nil)
        let refusal = ledger.spend(capUSD: 1).refusal
        #expect(refusal == Messages.monthlyCapReached(spentUSD: 1.05, capUSD: 1))
    }

    // MARK: - 401

    @Test("A 401 on a request that carried a key forgets that store's key; the prewarm (no key) and other statuses do not")
    func watcherForgets() async throws {
        let forgets = Locked(0)
        let rejected = KeyRejectionWatcher(FakeHTTP(status: 401, body: "{}")) { forgets.withLock { $0 += 1 } }
        var keyed = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        keyed.setValue("test-key", forHTTPHeaderField: "x-api-key")
        _ = try await rejected.send(keyed)
        #expect(forgets.current == 1)
        _ = try await rejected.send(URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!))
        #expect(forgets.current == 1)
        let fine = KeyRejectionWatcher(FakeHTTP(status: 200, body: "{}")) { forgets.withLock { $0 += 1 } }
        _ = try await fine.send(keyed)
        #expect(forgets.current == 1)
    }

    @Test("End to end: a rejected key is reported readably and read from the store again on the next request")
    func rejectedKeyReadAgain() async {
        let secrets = FakeSecrets(value: "test-key")
        let http = FakeHTTP(status: 401, body: #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#)
        let meter = CostMeter()
        let services = LiveComposition.modelServices(secrets: secrets, http: http, costMeter: meter)
        let harness = Harness(mode: .act, executor: services.executor, costMeter: meter)
        await harness.run(Sample.modelUtterance)
        #expect(harness.events.failures == [Messages.keyRejected])
        #expect(Messages.keyRejected == "Anthropic non accetta la tua chiave API: controllala in Impostazioni › Chiave API.")
        let readsAfterFirst = secrets.readCount

        await harness.run(Sample.modelUtterance)
        #expect(secrets.readCount == readsAfterFirst + 1)
        #expect(http.sent.count == 2)
    }
}
