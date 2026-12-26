// OnlySkyKit — «rifai quello di ieri»: what the owner asked on an earlier day, from the activity log already on this Mac (`ReasonedJSONLJournal`).
// Nothing more is stored for it. Read only when the owner's own words speak of a day (`EarlierDay`), and then sent to the model that answers:
// the owner's words of that day and the apps opened for them, never what was typed, answered or on the screen.
import Foundation
import OnlySkyContract
import OnlySkyCore

/// One request of that day.
public struct EarlierRequest: Equatable, Sendable {
    public let at: Date
    /// What was asked, then what was added while it ran.
    public let words: [String]
    public let apps: [String]
    public let wasDone: Bool
}

enum EarlierRequests {
    static let maxNoteLength = 1_100
    private static let maxWordsLength = 200
    /// Of a request; a file bigger than this is not a day's log.
    private static let maxFileBytes = 20_000_000

    private struct Added: Decodable {
        struct Instruction: Decodable {
            let text: String
            let delivery: JournalInstruction.Delivery
        }
        var instructions: [Instruction]?
    }

    /// The tasks begun in `interval`, oldest first; the quick orders only when there was no task.
    static func load(directory: URL, _ interval: DateInterval) -> [EarlierRequest] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var (tasks, orders): ([EarlierRequest], [EarlierRequest]) = ([], [])
        for line in lines(directory, interval) {
            let data = Data(line.utf8)
            guard let record = try? decoder.decode(TurnRecord.self, from: data), interval.start <= record.startedAt, record.startedAt < interval.end,
                  isRequest(record) else { continue }
            let added = (try? decoder.decode(Added.self, from: data))?.instructions?.filter { $0.delivery == .planner }.map(\.text) ?? []
            let request = EarlierRequest(
                at: record.startedAt, words: [record.utterance] + added, apps: apps(record), wasDone: record.error == nil
            )
            if ["instant", "element"].contains(record.route) { orders.append(request) } else { tasks.append(request) }
        }
        return (tasks.isEmpty ? orders : tasks).sorted { $0.at < $1.at }
    }

    private static func isRequest(_ record: TurnRecord) -> Bool {
        !record.utterance.isEmpty && !["", "stop", Session.talkRouteName, Session.boardRouteName, Session.dictationRouteName, TurnRun.selectionRouteName].contains(record.route)
            && EarlierDay.interval(record.utterance, now: record.startedAt) == nil && !TurnMemory.isContinuation(record.utterance)
    }

    /// Those that did open: a refused one was not used that day.
    private static func apps(_ record: TurnRecord) -> [String] {
        var apps: [String] = []
        for (action, outcome) in zip(record.actions, record.outcomes) where outcome == "ok" {
            if case .open(let app)? = try? ActionParser.parse(action), !apps.contains(app) { apps.append(app) }
        }
        return apps
    }

    /// The day files the interval touches, whatever the time zone their names were made in.
    private static func lines(_ directory: URL, _ interval: DateInterval) -> [String] {
        let days = DateFormatter()
        days.locale = Locale(identifier: "en_US_POSIX")
        days.dateFormat = "yyyy-MM-dd"
        let (first, last) = (days.string(from: interval.start.addingTimeInterval(-86_400)), days.string(from: interval.end.addingTimeInterval(86_400)))
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.hasSuffix(".jsonl") && first <= $0.prefix(10) && $0.prefix(10) <= last }.sorted()
        return names.flatMap { name -> [String] in
            let file = directory.appendingPathComponent(name)
            guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= maxFileBytes,
                  let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
            return text.components(separatedBy: "\n")
        }
    }

    /// The owner forgets it all: the log's own files go to the Trash, nothing else of the folder does. Whether all of them went.
    static func forget(directory: URL, trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) -> Bool {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).filter { $0.hasSuffix(".jsonl") }.sorted()
        return names.reduce(true) { all, name in (try? trash(directory.appendingPathComponent(name))) != nil && all }
    }

    /// For the model, the oldest left out until it fits.
    static func note(_ requests: [EarlierRequest]) -> String {
        guard !requests.isEmpty else {
            return tr("Nel diario di OnlySky non c'è nessuna richiesta del giorno di cui parla l'utente: diglielo e chiedi che cosa fare, senza indovinare.",
                "OnlySky’s activity log has no request from the day the user speaks of: tell them and ask what to do, without guessing.")
        }
        let title = tr("Dal diario di OnlySky, quello che l'utente chiese quel giorno (parole di allora: servono a capire la richiesta di adesso):",
            "From OnlySky’s activity log, what the user asked for on that day (words said then: they serve to understand the present request):")
        var lines = requests.map(line)
        while lines.count > 1, title.count + lines.reduce(0, { $0 + $1.count + 1 }) > maxNoteLength { lines.removeFirst() }
        return TurnMemory.clipLines(([title] + lines).joined(separator: "\n"), maxNoteLength)
    }

    private static func line(_ request: EarlierRequest) -> String {
        let when = request.at.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute().locale(AppLanguage.current.locale))
        let words = request.words.map { TurnMemory.clip($0, maxWordsLength) }.map { tr("«\($0)»", "“\($0)”") }.joined(separator: tr(", poi ", ", then "))
        let apps = request.apps.isEmpty ? [] : [tr("app: ", "apps: ") + request.apps.map { TurnMemory.clip($0, ActionSummary.maxLabelLength) }.joined(separator: ", ")]
        return when + ": " + ([words] + apps + [request.wasDone ? tr("fatto", "done") : tr("non finito", "not finished")]).joined(separator: " — ")
    }
}

extension Session {
    /// What was asked on the day `utterance` speaks of; nil when it speaks of none.
    func earlierDayNote(_ utterance: String, now: Date) -> String? {
        guard let earlierRequests = deps.earlierRequests, let interval = EarlierDay.interval(utterance, now: now) else { return nil }
        return EarlierRequests.note(earlierRequests(interval))
    }

    /// The note for a reply in words: that day's requests, then the recent turns.
    func memoryContext(for utterance: String, now: Date) -> String? {
        let parts = [earlierDayNote(utterance, now: now), memoryContext(now: now)].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }
}
