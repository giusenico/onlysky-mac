// «Rifai quello di ieri»: the day's requests come from the activity log already on the Mac, and reach a model only when the owner speaks of them.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

@Suite("What was asked on an earlier day")
struct EarlierRequestsTests {
    /// 1970-01-11, a day before the harness's clock, and the day it lasts.
    private static let yesterday = Date(timeIntervalSince1970: 1_000_000 - 86_400)
    private static let day = DateInterval(start: yesterday.addingTimeInterval(-30_000), duration: 60_000)

    private static func record(_ utterance: String, route: String = "planner", after minutes: Double = 0, actions: [String] = [], error: String? = nil) -> TurnRecord {
        TurnRecord(startedAt: yesterday.addingTimeInterval(minutes * 60), utterance: utterance, route: route, actions: actions, outcomes: actions.map { _ in "ok" }, error: error)
    }

    private func load(_ records: [(TurnRecord, JournalDetails)], in interval: DateInterval = day) -> [EarlierRequest] {
        let directory = ReasonedJournalTests.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let journal = ReasonedJSONLJournal(directory: directory)
        for (record, details) in records { journal.append(record, details: details) }
        return EarlierRequests.load(directory: directory, interval)
    }

    @Test("The tasks of that day: the owner's words, what they added while it ran, the apps opened; never what was typed or answered")
    func tasks() {
        var details = JournalDetails()
        details.reply = "La password è pippo"
        details.instructions = [
            JournalInstruction(text: "solo quelle non lette", at: Self.yesterday, delivery: .planner),
            JournalInstruction(text: "lascia stare", at: Self.yesterday, delivery: .discarded),
        ]
        let found = load([
            (Self.record("Scorri giù", route: "instant"), JournalDetails()),
            (Self.record("Riassumi le mail di Marco", after: 1, actions: [#"open "Mail""#, #"type "segreto""#, #"open "Note""#, #"open "Mail""#]), details),
            (Self.record("Come stai?", route: "conversation", after: 2), JournalDetails()),
            (Self.record("Rifai quello di ieri", after: 3), JournalDetails()),
            (Self.record("Crea la tabella", after: 4, error: "limite"), JournalDetails()),
            (Self.record("Domani", after: 60 * 24 * 3), JournalDetails()),
        ])
        #expect(found == [
            EarlierRequest(at: Self.yesterday.addingTimeInterval(60), words: ["Riassumi le mail di Marco", "solo quelle non lette"], apps: ["Mail", "Note"], wasDone: true),
            EarlierRequest(at: Self.yesterday.addingTimeInterval(240), words: ["Crea la tabella"], apps: [], wasDone: false),
        ])
    }

    @Test("A day of quick orders only: those")
    func quickOrders() {
        let found = load([(Self.record("Apri Spotify", route: "instant", actions: [#"open "Spotify""#]), JournalDetails()), (Self.record("stop", route: "stop"), JournalDetails())])
        #expect(found.map(\.words) == [["Apri Spotify"]])
    }

    @Test("No folder, and lines that are not records: nothing")
    func nothing() throws {
        let directory = ReasonedJournalTests.temporaryDirectory()
        #expect(EarlierRequests.load(directory: directory, Self.day).isEmpty)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("{}\nrotto\n".utf8).write(to: directory.appendingPathComponent("1970-01-11.jsonl"))
        #expect(EarlierRequests.load(directory: directory, Self.day).isEmpty)
    }

    private static func harness(_ found: [EarlierRequest], asked: Locked<[DateInterval]>, planner: FakePlanner, responder: FakeResponder? = nil) -> Harness {
        Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), responder: responder,
            wiring: { deps in
                deps.earlierRequests = { interval in
                    asked.withLock { $0.append(interval) }
                    return found
                }
            }
        )
    }

    @Test("«Rifai quello di ieri» goes to the planner with that day's requests, said to be the past")
    func reachesThePlanner() async throws {
        let (asked, planner) = (Locked<[DateInterval]>([]), FakePlanner([]))
        let harness = Self.harness(
            [EarlierRequest(at: Self.yesterday, words: ["Riassumi le mail di Marco", "solo quelle non lette"], apps: ["Mail"], wasDone: true)],
            asked: asked, planner: planner
        )
        await harness.run("Rifai quello di ieri")
        let context = try #require(planner.contexts.last ?? nil)
        #expect(context.contains("«Riassumi le mail di Marco», poi «solo quelle non lette» — app: Mail — fatto"))
        #expect(context.hasPrefix("Dal diario di OnlySky, quello che l'utente chiese quel giorno"))
        #expect(asked.current.count == 1)
    }

    @Test("Nothing in the log for that day: the planner is told so, not left to guess")
    func toldThereIsNothing() async throws {
        let (asked, planner) = (Locked<[DateInterval]>([]), FakePlanner([]))
        await Self.harness([], asked: asked, planner: planner).run("Rifai quello di ieri")
        #expect(try #require(planner.contexts.last ?? nil).contains("nessuna richiesta"))
    }

    @Test("Any other sentence reads no log")
    func otherSentences() async {
        let (asked, planner) = (Locked<[DateInterval]>([]), FakePlanner([]))
        let harness = Self.harness([EarlierRequest(at: Self.yesterday, words: ["x"], apps: [], wasDone: true)], asked: asked, planner: planner)
        await harness.run("Cerca nella posta la mail di ieri di Marco")
        #expect(asked.current.isEmpty && planner.contexts == [nil])
    }

    @Test("Forgetting: the log's own files go to the Trash, anything else in the folder stays")
    func forgets() throws {
        let directory = ReasonedJournalTests.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        ReasonedJSONLJournal(directory: directory).append(Self.record("Crea la tabella"))
        try Data("mio".utf8).write(to: directory.appendingPathComponent("appunti.txt"))
        var trashed: [String] = []
        #expect(EarlierRequests.forget(directory: directory) { trashed.append($0.lastPathComponent) })
        #expect(trashed == ["1970-01-11.jsonl"])
        #expect(!EarlierRequests.forget(directory: directory) { _ in throw CocoaError(.fileWriteNoPermission) })
    }

    @Test("The note keeps to its length: the oldest go first")
    func length() {
        let many = (0 ..< 40).map { EarlierRequest(at: Self.yesterday, words: ["richiesta \($0) " + String(repeating: "x", count: 300)], apps: [], wasDone: true) }
        let note = EarlierRequests.note(many)
        #expect(note.count <= EarlierRequests.maxNoteLength && note.contains("richiesta 39 ") && !note.contains("richiesta 0 "))
    }
}
