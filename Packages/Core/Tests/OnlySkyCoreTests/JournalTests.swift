import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private func temporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("onlysky-journal-tests", isDirectory: true)
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
}

private func decoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
}

private func lines(in url: URL) throws -> [String] {
    try String(contentsOf: url, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
}

/// 2026-03-12 23:30:00 UTC, a whole second (ISO-8601 dates carry no fraction).
private let lateEvening = Date(timeIntervalSince1970: 1_773_358_200)

private func sampleRecord(_ utterance: String = "scorri giù", startedAt: Date = lateEvening) -> TurnRecord {
    TurnRecord(
        id: UUID(),
        startedAt: startedAt,
        utterance: utterance,
        route: Route.instant([]).name,
        marks: [TurnClock.transcript.rawValue: 180, TurnClock.routed.rawValue: 182, TurnClock.executed.rawValue: 240],
        actions: ["scroll down 3"],
        outcomes: ["ok"],
        costUSD: 0.0012,
        error: nil
    )
}

@Suite("TurnClock and TurnRecord")
struct TurnRecordTests {
    @Test("clock names are stable")
    func clocks() {
        #expect(TurnClock.allCases.map(\.rawValue) == ["speechEnd", "transcript", "routed", "firstToken", "firstLine", "executed", "settled"])
    }

    @Test("TurnRecord round-trips through JSON with ISO-8601 dates")
    func codable() throws {
        var record = sampleRecord()
        record.error = "network"
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(record)
        #expect(String(decoding: data, as: UTF8.self).contains("\"2026-03-12T23:30:00Z\""))
        #expect(try decoder().decode(TurnRecord.self, from: data) == record)
    }

    @Test("memberwise init defaults")
    func defaults() {
        let record = TurnRecord(startedAt: lateEvening, utterance: "x", route: "stop")
        #expect(record.marks.isEmpty && record.actions.isEmpty && record.outcomes.isEmpty)
        #expect(record.costUSD == 0)
        #expect(record.error == nil)
    }
}

@Suite("TurnRecorder")
struct TurnRecorderTests {
    @Test("marks are milliseconds since the end of speech, never negative")
    func marks() {
        let speechEnd = ContinuousClock.now
        var recorder = TurnRecorder(utterance: "scorri giù", startedAt: lateEvening, speechEnd: speechEnd)
        recorder.mark(.speechEnd, at: speechEnd)
        recorder.mark(.transcript, at: speechEnd + .milliseconds(180))
        recorder.mark(.routed, at: speechEnd + .microseconds(182_600))
        recorder.mark(.firstToken, at: speechEnd - .milliseconds(5))
        #expect(recorder.record.marks == ["speechEnd": 0, "transcript": 180, "routed": 182, "firstToken": 0])
        #expect(recorder.record.utterance == "scorri giù")
        #expect(recorder.record.startedAt == lateEvening)
    }

    @Test("actions are rendered as DSL lines next to their outcomes")
    func actions() {
        var recorder = TurnRecorder()
        recorder.append(.press(3), outcome: .ok)
        recorder.append(.type(element: nil, text: "ciao"), outcome: .staleTarget)
        recorder.append(.key(chord([.cmd], "q")), outcome: .failed("timeout"))
        recorder.append(.press(4), outcome: "denied: app esclusa")
        // A text that was never typed is not written down either.
        #expect(recorder.record.actions == ["press #3", "type <redacted>", "key cmd+q", "press #4"])
        #expect(recorder.record.outcomes == ["ok", "staleTarget", "failed: timeout", "denied: app esclusa"])
    }

    @Test("Typed text is never journaled for a secure target or a denied action")
    func redaction() {
        var recorder = TurnRecorder()
        let secure = element(2, "Password", role: "AXSecureTextField", secure: true)
        recorder.append(.type(element: nil, text: "hunter2"), outcome: .ok, target: secure)
        recorder.append(.type(element: 2, text: "hunter2"), outcome: "dryRun", target: secure)
        recorder.appendDenied(.type(element: nil, text: "rm -rf /"), reason: "comando vietato: rm -rf")
        recorder.append(.type(element: nil, text: "sudo x"), outcome: "denied: comando vietato: sudo")
        recorder.appendDenied(.press(3), reason: "azione vietata")
        recorder.append(.type(element: nil, text: "ciao"), outcome: .ok, target: element(5, "Messaggio", role: "AXTextField"))
        #expect(recorder.record.actions == [
            "type <redacted>", "type #2 <redacted>", "type <redacted>", "type <redacted>", "press #3", "type \"ciao\"",
        ])
        #expect(recorder.record.outcomes == [
            "ok", "dryRun", "denied: comando vietato: rm -rf", "denied: comando vietato: sudo", "denied: azione vietata", "ok",
        ])
        #expect(!recorder.record.actions.joined().contains("hunter2"))
    }

    @Test("route, cost and error are plain fields")
    func fields() {
        var recorder = TurnRecorder()
        recorder.record.route = Route.executor.name
        recorder.record.costUSD += 0.003
        recorder.record.error = "429"
        #expect(recorder.record.route == "executor")
        #expect(recorder.record.costUSD == 0.003)
        #expect(recorder.record.error == "429")
    }
}

@Suite("JSONLJournal")
struct JSONLJournalTests {
    @Test("one valid JSON line per record, in a per-day file, directory created if missing")
    func writesLines() throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let directory = base.appendingPathComponent("nested/journal", isDirectory: true)
        let journal = JSONLJournal(directory: directory, timeZone: TimeZone(identifier: "UTC")!)
        let first = sampleRecord("scorri giù")
        let second = sampleRecord("apri Safari")
        journal.append(first)
        journal.append(second)

        let file = directory.appendingPathComponent("2026-03-12.jsonl")
        let content = try lines(in: file)
        #expect(content.count == 3)
        #expect(content.last == "")
        let decoded = try content.dropLast().map { try decoder().decode(TurnRecord.self, from: Data($0.utf8)) }
        #expect(decoded == [first, second])
        #expect(journal.writeFailures == 0)
    }

    @Test("the day follows the journal's time zone")
    func dayByTimeZone() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        JSONLJournal(directory: directory, timeZone: TimeZone(identifier: "Europe/Rome")!).append(sampleRecord())
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("2026-03-13.jsonl").path))
        JSONLJournal(directory: directory, timeZone: TimeZone(identifier: "UTC")!).append(sampleRecord())
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("2026-03-12.jsonl").path))
    }

    @Test("records of different days go to different files")
    func separateDays() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let journal = JSONLJournal(directory: directory, timeZone: TimeZone(identifier: "UTC")!)
        journal.append(sampleRecord(startedAt: lateEvening))
        journal.append(sampleRecord(startedAt: lateEvening.addingTimeInterval(3_600)))
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
        #expect(files == ["2026-03-12.jsonl", "2026-03-13.jsonl"])
    }

    @Test("the public init uses the local time zone")
    func publicInit() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date()
        JSONLJournal(directory: directory).append(sampleRecord(startedAt: now))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        let name = String(format: "%04d-%02d-%02d.jsonl", parts.year!, parts.month!, parts.day!)
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path))
    }

    @Test("concurrent appends lose no lines and never interleave")
    func concurrent() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let journal = JSONLJournal(directory: directory, timeZone: TimeZone(identifier: "UTC")!)
        let records = (0..<400).map { sampleRecord("frase \($0) " + String(repeating: "x", count: $0 % 50)) }
        await withTaskGroup(of: Void.self) { group in
            for record in records {
                group.addTask { journal.append(record) }
            }
        }
        let content = try lines(in: directory.appendingPathComponent("2026-03-12.jsonl")).dropLast()
        #expect(content.count == records.count)
        let decoded = try content.map { try decoder().decode(TurnRecord.self, from: Data($0.utf8)) }
        #expect(Set(decoded.map(\.id)) == Set(records.map(\.id)))
    }

    @Test("text with newlines and quotes stays on one line")
    func escaping() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let journal = JSONLJournal(directory: directory, timeZone: TimeZone(identifier: "UTC")!)
        var record = sampleRecord("riga uno\nriga \"due\"\r\n🚀")
        record.actions = ["type \"a\\nb\""]
        journal.append(record)
        let content = try lines(in: directory.appendingPathComponent("2026-03-12.jsonl"))
        #expect(content.count == 2)
        #expect(try decoder().decode(TurnRecord.self, from: Data(content[0].utf8)) == record)
    }

    @Test("append-only: a second journal on the same directory keeps earlier lines")
    func appendOnly() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let utc = TimeZone(identifier: "UTC")!
        JSONLJournal(directory: directory, timeZone: utc).append(sampleRecord("uno"))
        JSONLJournal(directory: directory, timeZone: utc).append(sampleRecord("due"))
        let content = try lines(in: directory.appendingPathComponent("2026-03-12.jsonl")).dropLast()
        let utterances = try content.map { try decoder().decode(TurnRecord.self, from: Data($0.utf8)).utterance }
        #expect(utterances == ["uno", "due"])
    }

    @Test("a non-finite cost does not lose the line")
    func nonFiniteCost() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let journal = JSONLJournal(directory: directory, timeZone: TimeZone(identifier: "UTC")!)
        var record = sampleRecord()
        record.costUSD = .nan
        journal.append(record)
        let content = try lines(in: directory.appendingPathComponent("2026-03-12.jsonl"))
        let decoded = try decoder().decode(TurnRecord.self, from: Data(content[0].utf8))
        #expect(decoded.costUSD == 0)
        #expect(decoded.id == record.id)
    }

    @Test("an unwritable location never throws or crashes; the failure is counted")
    func unwritable() throws {
        let base = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let blocker = base.appendingPathComponent("not-a-directory")
        try Data("x".utf8).write(to: blocker)
        let journal = JSONLJournal(directory: blocker.appendingPathComponent("journal"), timeZone: TimeZone(identifier: "UTC")!)
        journal.append(sampleRecord())
        journal.append(sampleRecord())
        #expect(journal.writeFailures == 2)
    }

    @Test("journal files are private to the user")
    func permissions() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        JSONLJournal(directory: directory, timeZone: TimeZone(identifier: "UTC")!).append(sampleRecord())
        let attributes = try FileManager.default.attributesOfItem(atPath: directory.appendingPathComponent("2026-03-12.jsonl").path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test("JSONLJournal is usable through the JournalWriting protocol")
    func protocolUse() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let writer: any JournalWriting = JSONLJournal(directory: directory, timeZone: TimeZone(identifier: "UTC")!)
        writer.append(sampleRecord())
        #expect(try lines(in: directory.appendingPathComponent("2026-03-12.jsonl")).count == 2)
    }
}
