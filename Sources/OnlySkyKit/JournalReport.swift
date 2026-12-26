// OnlySkyKit — the per-route report behind `onlysky bench journal`: reads the local JSONL
// journal, groups turns by route, and gives count, median and p95 of the recorded clocks plus the cost.
// Local files only, no network; nothing of the utterances is printed.
import Foundation
import OnlySkyContract
import OnlySkyCore

public struct JournalReport: Equatable, Sendable {
    /// Count, median and 95th percentile of one clock (milliseconds since the end of speech), nearest-rank:
    /// the value at rank ⌈p·n⌉ of the sorted samples (the lower middle one for an even count's median).
    public struct Stats: Equatable, Sendable {
        public let count: Int
        public let median: Int
        public let p95: Int

        public init?(_ samples: [Int]) {
            guard !samples.isEmpty else { return nil }
            let sorted = samples.sorted()
            func rank(_ fraction: Double) -> Int {
                sorted[max(0, Int((fraction * Double(sorted.count)).rounded(.up)) - 1)]
            }
            count = sorted.count
            median = rank(0.5)
            p95 = rank(0.95)
        }
    }

    public struct RouteSummary: Equatable, Sendable {
        public let route: String
        public let turns: Int
        /// The first action performed (`executed`).
        public let firstAction: Stats?
        /// The model's first token (`firstToken`), on the turns that recorded one.
        public let firstToken: Stats?
        /// The first words of a reply on screen (`JournalDetails.firstWordsMs`), on the turns that had any.
        public let firstWords: Stats?
        /// The turn's last recorded clock: the journal has no end mark, so this is the latest of the marks.
        public let total: Stats?
        public let costUSD: Double
    }

    public let routes: [RouteSummary]
    public let turns: Int
    public let costUSD: Double
    /// Waits the owner's words ended early; times a turn waited before an action while they spoke, and how long in all.
    public let waitsCut: Int
    public let holds: Int
    public let holdMs: Int
    /// Lines that were not a journal record (blank lines are not counted).
    public let malformedLines: Int

    /// Routes in the order of the pipeline's tiers; any other name after them, alphabetically.
    static let routeOrder = ["stop", "instant", "element", Session.talkRouteName, Session.boardRouteName, Session.dictationRouteName, TurnRun.selectionRouteName, "executor", "planner", "background"]

    /// The details of a line the report counts (`ReasonedJournalLine`); older lines have none.
    private struct Details: Decodable {
        var firstWordsMs: Int?
        var waitsCut: Int?
        var holds: Int?
        var holdMs: Int?
    }

    /// Aggregates journal lines; records that started before `cutoff` are left out.
    public static func aggregate(_ lines: some Sequence<String>, since cutoff: Date? = nil) -> JournalReport {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var malformed = 0
        var byRoute: [String: [(record: TurnRecord, details: Details)]] = [:]
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            guard let record = try? decoder.decode(TurnRecord.self, from: Data(trimmed.utf8)) else {
                malformed += 1
                continue
            }
            if let cutoff, record.startedAt < cutoff { continue }
            // The end of a background task is no turn.
            if record.route == Session.backgroundEndRouteName { continue }
            let details = (try? decoder.decode(Details.self, from: Data(trimmed.utf8))) ?? Details()
            byRoute[record.route.isEmpty ? "?" : record.route, default: []].append((record, details))
        }
        let names = byRoute.keys.sorted { lhs, rhs in
            let (left, right) = (routeOrder.firstIndex(of: lhs) ?? routeOrder.count, routeOrder.firstIndex(of: rhs) ?? routeOrder.count)
            return left == right ? lhs < rhs : left < right
        }
        let routes = names.map { name -> RouteSummary in
            let turns = byRoute[name] ?? []
            let records = turns.map(\.record)
            return RouteSummary(
                route: name, turns: records.count,
                firstAction: Stats(records.compactMap { $0.marks[TurnClock.executed.rawValue] }),
                firstToken: Stats(records.compactMap { $0.marks[TurnClock.firstToken.rawValue] }),
                firstWords: Stats(turns.compactMap(\.details.firstWordsMs)),
                total: Stats(records.compactMap { $0.marks.values.max() }),
                costUSD: records.reduce(0) { $0 + $1.costUSD }
            )
        }
        let details = byRoute.values.joined().map(\.details)
        return JournalReport(
            routes: routes, turns: routes.reduce(0) { $0 + $1.turns },
            costUSD: routes.reduce(0) { $0 + $1.costUSD },
            waitsCut: details.reduce(0) { $0 + ($1.waitsCut ?? 0) },
            holds: details.reduce(0) { $0 + ($1.holds ?? 0) },
            holdMs: details.reduce(0) { $0 + ($1.holdMs ?? 0) },
            malformedLines: malformed
        )
    }

    /// The last `days` days of the journal in `directory` (today included, local days, as `JSONLJournal`
    /// names its `yyyy-MM-dd.jsonl` files). A missing directory is an empty report.
    public static func load(
        directory: URL = LiveComposition.journalDirectory, days: Int, now: Date = Date(), calendar: Calendar = .current
    ) -> JournalReport {
        let firstDay = calendar.date(byAdding: .day, value: -(max(1, days) - 1), to: calendar.startOfDay(for: now)) ?? now
        let parts = calendar.dateComponents([.year, .month, .day], from: firstDay)
        let firstName = String(format: "%04d-%02d-%02d.jsonl", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.hasSuffix(".jsonl") && $0.count == firstName.count && $0 >= firstName }
            .sorted()
        let lines = files.lazy.flatMap { name -> [String] in
            guard let text = try? String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8) else { return [] }
            return text.components(separatedBy: "\n")
        }
        return aggregate(lines, since: firstDay)
    }

    /// The report as printed by `onlysky bench journal`.
    public func rendered(days: Int) -> [String] {
        let cost = Self.dollars(costUSD)
        let english = "Journal of the last \(days == 1 ? "day" : "\(days) days"): \(turns) \(turns == 1 ? "turn" : "turns"), total cost \(cost)"
        var lines = [tr("Diario degli ultimi \(days) giorni: \(turns) turni, costo totale \(cost)", english)]
        if turns == 0 { lines.append(tr("  nessun turno registrato in questo periodo", "  no turn recorded in this period")) }
        for route in routes {
            lines.append(tr("\(route.route): \(route.turns) turni, costo \(Self.dollars(route.costUSD))",
                "\(route.route): \(route.turns) \(route.turns == 1 ? "turn" : "turns"), cost \(Self.dollars(route.costUSD))"))
            lines.append(tr("  prima azione:   \(Self.describe(route.firstAction))", "  first action:   \(Self.describe(route.firstAction))"))
            lines.append(tr("  primo token:    \(Self.describe(route.firstToken))", "  first token:    \(Self.describe(route.firstToken))"))
            if let firstWords = route.firstWords {
                lines.append(tr("  prime parole:   \(Self.describe(firstWords))", "  first words:    \(Self.describe(firstWords))"))
            }
            lines.append(tr("  totale (ultimo segno registrato): \(Self.describe(route.total))",
                "  total (last mark recorded): \(Self.describe(route.total))"))
        }
        if waitsCut > 0 { lines.append(tr("attese interrotte dalle tue parole: \(waitsCut)", "waits cut short by your words: \(waitsCut)")) }
        if holds > 0 {
            lines.append(tr("pause mentre parlavi: \(holds) (\(holdMs) ms in tutto)", "pauses while you were speaking: \(holds) (\(holdMs) ms in all)"))
        }
        if malformedLines > 0 { lines.append(tr("righe non leggibili saltate: \(malformedLines)", "unreadable lines skipped: \(malformedLines)")) }
        return lines
    }

    private static func describe(_ stats: Stats?) -> String {
        guard let stats else { return "—" }
        return tr("mediana \(stats.median) ms, p95 \(stats.p95) ms (\(stats.count) misure)",
            "median \(stats.median) ms, p95 \(stats.p95) ms (\(stats.count) \(stats.count == 1 ? "sample" : "samples"))")
    }

    private static func dollars(_ amount: Double) -> String {
        String(format: "$%.4f", amount)
    }
}
