// The journal file. Kit writes `JSONLJournal`'s line plus `outcomeReasons`; `bench journal`
// (JournalReport) reads it and older lines alike. Files go to a fresh temporary directory only.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("Journal with outcome reasons")
struct ReasonedJournalTests {
    static func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("OnlySkyKitTests-journal-\(UUID().uuidString)", isDirectory: true)
    }

    static let record = TurnRecord(
        id: UUID(uuidString: "6F0B3C1E-1D2A-4C55-9A7E-0B1C2D3E4F50")!,
        startedAt: Date(timeIntervalSince1970: 1_773_321_200),   // 2026-03-12, 13:13 UTC
        utterance: "apri una nuova scheda", route: "planner", marks: ["speechEnd": 0, "executed": 2_400],
        actions: ["key cmd+t", "key return"], outcomes: ["ok", "staleTarget"], costUSD: 0.012, error: nil
    )

    private func lines(in directory: URL) throws -> [String] {
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        return try files.flatMap { try String(contentsOf: $0, encoding: .utf8).split(separator: "\n").map(String.init) }
    }

    private func object(_ line: String) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
    }

    @Test("The line is JSONLJournal's line plus outcomeReasons, one per outcome; same file name and permissions")
    func sameLinePlusReasons() throws {
        let reasoned = Self.temporaryDirectory()
        let plain = Self.temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: reasoned)
            try? FileManager.default.removeItem(at: plain)
        }
        let utc = TimeZone(identifier: "UTC")!
        let journal = ReasonedJSONLJournal(directory: reasoned, timeZone: utc)
        journal.append(Self.record, outcomeReasons: ["", "screen-changed-since-screenshot: schermo cambiato"])
        JSONLJournal(directory: plain).append(Self.record)

        let written = try lines(in: reasoned)
        #expect(written.count == 1)
        #expect(journal.writeFailures == 0)
        let line = try #require(written.first)
        var withReasons = try object(line)
        #expect(withReasons["outcomeReasons"] as? [String] == ["", "screen-changed-since-screenshot: schermo cambiato"])
        withReasons["outcomeReasons"] = nil
        // One confirmation per action (null: none asked) and the time spent in panels.
        #expect((withReasons["confirmations"] as? [Any])?.allSatisfy { $0 is NSNull } == true)
        #expect((withReasons["confirmations"] as? [Any])?.count == Self.record.actions.count)
        #expect(withReasons["confirmationWaitMs"] as? Int == 0)
        #expect(withReasons["reply"] == nil && withReasons["ended"] == nil)
        withReasons["confirmations"] = nil
        withReasons["confirmationWaitMs"] = nil
        let original = try object(try #require(try lines(in: plain).first))
        #expect(NSDictionary(dictionary: withReasons).isEqual(to: original))

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        #expect(try decoder.decode(TurnRecord.self, from: Data(line.utf8)) == Self.record)

        let file = try #require(try FileManager.default.contentsOfDirectory(at: reasoned, includingPropertiesForKeys: nil).first)
        #expect(file.lastPathComponent == "2026-03-12.jsonl")
        let filePermissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        let directoryPermissions = try FileManager.default.attributesOfItem(atPath: reasoned.path)[.posixPermissions] as? Int
        #expect(filePermissions == 0o600)
        #expect(directoryPermissions == 0o700)
    }

    @Test("Reasons are aligned to the outcomes: missing ones are \"\", extra ones dropped; plain append writes \"\"s")
    func alignedToOutcomes() throws {
        let directory = Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let journal = ReasonedJSONLJournal(directory: directory, timeZone: TimeZone(identifier: "UTC")!)
        journal.append(Self.record, outcomeReasons: ["actor-stale"])
        journal.append(Self.record, outcomeReasons: ["", "a", "b"])
        journal.append(Self.record)

        let reasons = try lines(in: directory).map { try object($0)["outcomeReasons"] as? [String] }
        #expect(reasons == [["actor-stale", ""], ["", "a"], ["", ""]])
    }

    @Test("bench journal reads new lines and old lines without outcomeReasons alike")
    func reportReadsBoth() throws {
        let directory = Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        ReasonedJSONLJournal(directory: directory, timeZone: TimeZone(identifier: "UTC")!)
            .append(Self.record, outcomeReasons: ["", "actor-stale"])
        let new = try #require(try lines(in: directory).first)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let old = String(data: try encoder.encode(Self.record), encoding: .utf8) ?? ""
        #expect(!old.contains("outcomeReasons"))

        let report = JournalReport.aggregate([new, old])
        #expect(report.turns == 2)
        #expect(report.malformedLines == 0)
        #expect(report.routes.map(\.route) == ["planner"])
    }

    @Test("A turn's reasons reach a reasoned journal; a plain JournalWriting still gets the record")
    func plainJournalStillWorks() async {
        final class PlainJournal: JournalWriting, @unchecked Sendable {
            let records = Locked<[TurnRecord]>([])
            func append(_ record: TurnRecord) { records.withLock { $0.append(record) } }
        }
        let plain = PlainJournal()
        let reader = FakeReader(Sample.snapshot())
        var deps = SessionDependencies(
            ui: reader, actor: FakeActor(), settler: FakeSettler(), capturer: FakeCapturer(), transcriber: FakeTranscriber(),
            speaker: FakeSpeaker(), audio: FakeAudio(), input: FakeInput(), confirmer: FakeConfirmer(answer: false),
            executor: FakeExecutor(lines: ["press #99"]), gate: SafetyGate(), journal: plain, costMeter: CostMeter(), escalation: nil
        )
        deps.secureInput = SecureInputProbe { false }
        let session = Session(deps: deps, mode: .dryRun, limits: RunLimits(), timing: SessionTiming.live)
        await session.handle(utterance: Sample.modelUtterance)
        #expect(await eventually { plain.records.current.count == 1 })
        #expect(plain.records.current.first?.outcomes == ["skipped"])
    }

    // MARK: - When each action ended

    @Test("One time per action, whatever became of it, never decreasing, on the clock of the marks")
    func actionTimes() async throws {
        let pause: FakePlanner.Step = .call { try? await Task.sleep(for: .milliseconds(30)) }
        // Done, denied (a letter for a password field), skipped (no such element), then the planner's own question, refused.
        let planner = FakePlanner([
            .capture, .perform(PlannerSample.onSalva), pause, .perform(.type(element: 9, text: "segreto")), pause, .perform(.press(99)), pause,
            .confirmAt("Elimino il file", CGPoint(x: 130, y: 115)),
        ], outcome: .done(summary: "Fatto."))
        let secret = element(9, "AXSecureTextField", "Password", x: 10, y: 400, width: 200, height: 24, secure: true)
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot(elements: PlannerSample.elements + [secret])),
            gate: SafetyGate(policy: SafetyPolicy(profile: .relaxed)),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), capturer: FakeCapturer(frame: PlannerSample.frame)
        )
        await harness.run(Sample.modelUtterance)

        let record = try #require(harness.journal.records.first)
        let times = try #require(harness.journal.details.first ?? nil).actionMs
        #expect(record.outcomes.map { String($0.prefix(6)) } == ["ok", "denied", "skippe", "denied"])
        #expect(times.count == record.actions.count)
        #expect(times == times.sorted())
        #expect(zip(times, times.dropFirst()).allSatisfy { $1 - $0 >= 25 })
        #expect(try #require(times.first) >= (record.marks["executed"] ?? .max))
    }

    @Test("In the file beside the actions; absent with no actions, or when they are not known one by one; read as before")
    func actionTimesInTheFile() throws {
        let directory = Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let journal = ReasonedJSONLJournal(directory: directory, timeZone: TimeZone(identifier: "UTC")!)
        var idle = Self.record
        (idle.actions, idle.outcomes) = ([], [])
        journal.append(Self.record, details: JournalDetails(actionMs: [1_200, 3_400]))
        journal.append(idle, details: JournalDetails())
        journal.append(Self.record, details: JournalDetails(actionMs: [1_200]))
        journal.append(Self.record)

        let written = try lines(in: directory)
        #expect(try written.map { try object($0)["actionMs"] as? [Int] } == [[1_200, 3_400], nil, nil, nil])
        #expect(try written.dropFirst().allSatisfy { try object($0)["actionMs"] == nil })
        let report = JournalReport.aggregate(written)
        #expect(report.turns == 4)
        #expect(report.malformedLines == 0)
    }
}

@Suite("A journal that cannot be written")
struct UnwrittenJournalTests {
    @Test("The owner is told, once; the tasks go on")
    func toldOnce() async throws {
        // A file where the folder should be.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("journal-\(UUID().uuidString)")
        try Data().write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let harness = Harness(mode: .act, writesJournalTo: file)
        await harness.run("premi Salva")
        await harness.run("premi Salva")
        #expect(await eventually { harness.events.asides.map(\.text) == [Messages.journalNotWritten] })
        #expect(harness.actor.performed.count == 2)
    }
}
