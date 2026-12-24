// On talk-down the API connection is pre-opened when a model request may follow — a key is present, the monthly cap is not reached, the
// frontmost app is readable and not excluded — at most once every 30 s. `ClaudeClient.prewarm()` sends a bare HEAD (no key, no body);
// here it is a counter.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

@Suite("Connection pre-opened on talk-down")
struct PrewarmTests {
    private struct Unreadable: Error {}

    private func harness(
        reader: FakeReader = FakeReader(Sample.snapshot()), clock: Locked<Date>, count: Locked<Int>,
        ledger: MonthlyLedger? = nil
    ) async throws -> Harness {
        let harness = Harness(
            mode: .act, reader: reader, transcriber: FakeTranscriber(text: "scorri giù"), clock: clock,
            monthlyLedger: ledger, monthlyCapUSD: ledger == nil ? nil : 1,
            prewarm: { count.withLock { $0 += 1 } }
        )
        try harness.session.start()
        #expect(await eventually { harness.session.voiceStatus == .ready })
        return harness
    }

    /// One hold of the talk key, dropped silently (`talkCancelled`), back to idle.
    private func hold(_ harness: Harness, starts: Int) async {
        harness.input.send(.talkDown)
        #expect(await eventually { harness.audio.startCount == starts && harness.session.state == .listening })
        harness.input.send(.talkCancelled)
        #expect(await eventually { harness.session.state == .idle })
    }

    @Test("Pre-opened once on talk-down; not again within 30 s; again after")
    func onceEvery30Seconds() async throws {
        let clock = Locked(utcDate(2026, 12, 15))
        let count = Locked(0)
        let harness = try await harness(clock: clock, count: count)

        await hold(harness, starts: 1)
        #expect(await eventually { count.current == 1 })
        clock.withLock { $0 = $0.addingTimeInterval(29) }
        await hold(harness, starts: 2)
        try await Task.sleep(for: .milliseconds(100))
        #expect(count.current == 1)
        clock.withLock { $0 = $0.addingTimeInterval(2) }
        await hold(harness, starts: 3)
        #expect(await eventually { count.current == 2 })
    }

    @Test("Not pre-opened: excluded frontmost app, unreadable screen, monthly cap reached")
    func refusedCases() async throws {
        let excludedID = try #require(SafetyPolicy.default.excludedBundleIDs.sorted().first)
        let excluded = Sample.snapshot(app: "Gestore password", bundleID: excludedID, elements: [])
        let cases: [FakeReader] = [FakeReader(excluded), FakeReader(error: Unreadable())]
        for reader in cases {
            let count = Locked(0)
            let harness = try await harness(reader: reader, clock: Locked(utcDate(2026, 12, 15)), count: count)
            await hold(harness, starts: 1)
            try await Task.sleep(for: .milliseconds(100))
            #expect(count.current == 0)
        }

        let directory = makeUsageDirectory()
        defer { removeUsageDirectory(directory) }
        let clock = Locked(utcDate(2026, 12, 15))
        let ledger = testLedger(directory, clock: clock)
        _ = ledger.add(1.0, capUSD: 1)
        let count = Locked(0)
        let capped = try await harness(clock: clock, count: count, ledger: ledger)
        await hold(capped, starts: 1)
        try await Task.sleep(for: .milliseconds(100))
        #expect(count.current == 0)
    }

    // MARK: - The open microphone

    private func openMicrophone(front: String?, count: Locked<Int>, clock: Locked<Date>) async throws -> (Harness, FakeListener, FakeReader) {
        let listener = FakeListener()
        let reader = FakeReader(Sample.snapshot())
        let window = front.map { FrontWindow(bundleID: $0, appName: "App", frame: .zero) }
        let harness = Harness(
            mode: .act, reader: reader, clock: clock, prewarm: { count.withLock { $0 += 1 } }, continuousListener: listener,
            frontWindow: FakeFrontWindow(window)
        )
        try harness.session.start()
        #expect(await eventually { harness.session.voiceStatus == .ready })
        try await harness.session.setContinuousListening(true)
        return (harness, listener, reader)
    }

    @Test("Opened while OnlySky is spoken to, once in 30 s, without reading a table; never for talk between people")
    func whileSpeaking() async throws {
        let clock = Locked(utcDate(2026, 12, 15))
        let count = Locked(0)
        let (harness, listener, reader) = try await openMicrophone(front: "com.apple.Safari", count: count, clock: clock)
        listener.sayPartial("Marco, vieni a tavola", segment: 1)
        listener.sayPartial("Marco, vieni a tavola che è pronto", segment: 1)
        try await Task.sleep(for: .milliseconds(40))
        #expect(count.current == 0)
        listener.sayPartial("cerca un regalo", segment: 2)
        #expect(await eventually { count.current == 1 })
        listener.sayPartial("cerca un regalo su Amazon", segment: 2)
        listener.sayPartial("apri Safari", segment: 3)
        try await Task.sleep(for: .milliseconds(40))
        #expect(count.current == 1)
        clock.withLock { $0 = $0.addingTimeInterval(31) }
        listener.sayPartial("apri Note", segment: 4)
        #expect(await eventually { count.current == 2 })
        #expect(reader.calls == 0)
        #expect(harness.events.records.isEmpty)
    }

    @Test("Not while an excluded app, or none, is in front", arguments: [nil, SafetyPolicy.default.excludedBundleIDs.sorted().first])
    func whileSpeakingRefused(front: String?) async throws {
        let count = Locked(0)
        let (_, listener, _) = try await openMicrophone(front: front, count: count, clock: Locked(utcDate(2026, 12, 15)))
        listener.sayPartial("cerca un regalo", segment: 1)
        try await Task.sleep(for: .milliseconds(60))
        #expect(count.current == 0)
    }

    @Test("The live composition wires `ClaudeClient.prewarm()` only when a key is present")
    func wiredOnlyWithKey() {
        let withKey = LiveComposition.modelServices(secrets: FakeSecrets(value: "test-key"), http: FakeHTTP(status: 200, body: ""), costMeter: CostMeter())
        #expect(withKey.client != nil)
        let without = LiveComposition.modelServices(secrets: FakeSecrets(value: nil), http: FakeHTTP(status: 200, body: ""), costMeter: CostMeter())
        #expect(without.client == nil)
    }
}
