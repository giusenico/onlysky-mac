// N5: `onlysky bench journal` — the pure aggregation of journal lines by route (count, median, p95 of the
// clocks, cost), malformed lines skipped and counted, and the last-N-days file selection.
import Foundation
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Journal report (bench journal)")
struct JournalReportTests {
    static func line(_ route: String, marks: [String: Int], cost: Double = 0, at date: Date = Date(timeIntervalSince1970: 1_800_000_000)) -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let record = TurnRecord(startedAt: date, utterance: "frase privata", route: route, marks: marks, costUSD: cost)
        return String(decoding: (try? encoder.encode(record)) ?? Data(), as: UTF8.self)
    }

    @Test("Nearest-rank median and p95")
    func stats() throws {
        let ten = try #require(JournalReport.Stats((1...10).map { $0 * 100 }))
        #expect(ten.count == 10 && ten.median == 500 && ten.p95 == 1_000)
        let one = try #require(JournalReport.Stats([42]))
        #expect(one.median == 42 && one.p95 == 42)
        let unsorted = try #require(JournalReport.Stats([900, 100, 300]))
        #expect(unsorted.median == 300 && unsorted.p95 == 900)
        #expect(JournalReport.Stats([]) == nil)
    }

    @Test("Grouped by route in tier order; clocks where present; cost summed; malformed lines skipped and counted")
    func aggregate() throws {
        let lines = [
            Self.line("executor", marks: ["executed": 900, "firstToken": 400, "settled": 1_200], cost: 0.002),
            Self.line("instant", marks: ["executed": 30, "settled": 80]),
            Self.line("executor", marks: ["executed": 1_100, "firstToken": 500, "settled": 1_500], cost: 0.003),
            "{\"route\": \"executor\"",                       // cut off
            "non è JSON",
            "",                                               // blank: not counted
            Self.line("instant", marks: ["executed": 50, "settled": 90]),
            Self.line("stop", marks: [:]),
        ]
        let report = JournalReport.aggregate(lines)

        #expect(report.routes.map(\.route) == ["stop", "instant", "executor"])
        #expect(report.turns == 5)
        #expect(report.malformedLines == 2)
        #expect(abs(report.costUSD - 0.005) < 1e-12)

        let executor = try #require(report.routes.last)
        #expect(executor.turns == 2)
        #expect(executor.firstAction == JournalReport.Stats([900, 1_100]))
        #expect(executor.firstToken?.median == 400)
        #expect(executor.total?.p95 == 1_500)

        let instant = report.routes[1]
        #expect(instant.firstToken == nil)                  // no model, no first token
        #expect(instant.firstAction?.median == 30)

        let stop = report.routes[0]
        #expect(stop.firstAction == nil && stop.total == nil)

        let text = report.rendered(days: 7).joined(separator: "\n")
        #expect(text.contains("righe non leggibili saltate: 2"))
        #expect(!text.contains("frase privata"))
    }

    /// `line` with the details' own keys added, as `ReasonedJSONLJournal` writes them.
    static func line(_ route: String, marks: [String: Int], details: String) -> String {
        line(route, marks: marks).dropLast() + "," + details + "}"
    }

    @Test("Talk has its own row before the planner; first words, waits cut short and holds, only when there are any")
    func conversation() throws {
        let report = JournalReport.aggregate([
            Self.line("planner", marks: ["firstToken": 900], details: #""firstWordsMs":1000,"waitsCut":2,"holds":1,"holdMs":700"#),
            Self.line("conversation", marks: ["firstToken": 600], details: #""firstWordsMs":620"#),
            Self.line("conversation", marks: ["firstToken": 700], details: #""firstWordsMs":740"#),
        ])
        #expect(report.routes.map(\.route) == ["conversation", "planner"])
        #expect(report.routes.first?.firstWords == JournalReport.Stats([620, 740]))
        #expect(report.waitsCut == 2 && report.holds == 1 && report.holdMs == 700)
        let text = report.rendered(days: 7).joined(separator: "\n")
        #expect(text.contains("  prime parole:   mediana 620 ms"))
        #expect(text.contains("attese interrotte dalle tue parole: 2"))
        #expect(text.contains("pause mentre parlavi: 1 (700 ms in tutto)"))

        let older = JournalReport.aggregate([Self.line("planner", marks: [:])])
        #expect(older.routes.first?.firstWords == nil)
        #expect(!older.rendered(days: 7).joined(separator: "\n").contains("prime parole"))
    }

    @Test("Only the last N days: older files and records before the first day are left out")
    func lastDays() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("journal-report-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = utcDate(2026, 3, 12, hour: 15)
        let recent = utcDate(2026, 3, 6, hour: 9)          // day 7 of 7
        let old = utcDate(2026, 3, 5, hour: 23)            // day 8: out
        try (Self.line("instant", marks: ["executed": 40], at: old) + "\n").write(
            to: directory.appendingPathComponent("2026-03-05.jsonl"), atomically: true, encoding: .utf8)
        try ([Self.line("instant", marks: ["executed": 60], at: recent), "rotta"].joined(separator: "\n") + "\n").write(
            to: directory.appendingPathComponent("2026-03-06.jsonl"), atomically: true, encoding: .utf8)
        try (Self.line("planner", marks: ["executed": 4_000, "firstToken": 1_500], cost: 0.04, at: now) + "\n").write(
            to: directory.appendingPathComponent("2026-03-12.jsonl"), atomically: true, encoding: .utf8)
        try "ignorato".write(to: directory.appendingPathComponent("note.txt"), atomically: true, encoding: .utf8)

        let report = JournalReport.load(directory: directory, days: 7, now: now, calendar: calendar)
        #expect(report.routes.map(\.route) == ["instant", "planner"])
        #expect(report.routes.first?.firstAction?.median == 60)
        #expect(report.malformedLines == 1)

        let missing = JournalReport.load(directory: directory.appendingPathComponent("assente"), days: 7, now: now, calendar: calendar)
        #expect(missing.turns == 0 && missing.malformedLines == 0)
        #expect(missing.rendered(days: 7).contains("  nessun turno registrato in questo periodo"))
    }
}
