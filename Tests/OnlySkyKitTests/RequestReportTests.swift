// Each turn's line says what its requests to the model were, in numbers: until now the journal gave one sum of dollars, and a slow round could
// not be told from a big one. A request is in one line only, with the turn after it when it had none of its own (a sentence that was let go).
import Foundation
import OnlySkyContract
import OnlySkyModels
import Testing
@testable import OnlySkyKit

@Suite("The requests of each turn", .timeLimit(.minutes(1)))
struct RequestReportTests {
    @Test("One entry a request, with how many times it was sent; the next turn has its own only")
    func inTheJournal() async throws {
        let http = FakeHTTP(status: 503, body: "{}")
        let meter = CostMeter()
        let services = LiveComposition.modelServices(secrets: FakeSecrets(value: "chiave"), http: http, costMeter: meter, retryDelays: [0, 0])
        let harness = Harness(costMeter: meter, models: services)
        await harness.run(Sample.modelUtterance)
        await harness.run(Sample.modelUtterance)
        let requests = harness.journal.details.map { $0?.requests ?? [] }
        #expect(requests.map(\.count) == [1, 1])
        let first = try #require(requests.first?.first)
        #expect(first.model == "claude-haiku-5-5" && first.end == "http-503" && first.tries == 3 && first.bytes > 0)
        #expect(http.sent.count == 6)
    }

    @Test("Without delays a client sends once: only the app's own asks for more")
    func once() async {
        let http = FakeHTTP(status: 503, body: "{}")
        let services = LiveComposition.modelServices(secrets: FakeSecrets(value: "chiave"), http: http, costMeter: CostMeter())
        await Harness(models: services).run(Sample.modelUtterance)
        #expect(http.sent.count == 1)
    }

    @Test("In the file: the numbers; nothing where there was no request")
    func inTheFile() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "requests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let journal = ReasonedJSONLJournal(directory: directory, timeZone: TimeZone(identifier: "UTC")!)
        var report = RequestReport(model: "claude-sonnet-5-6", effort: "low")
        (report.totalMs, report.cacheRead, report.end) = (2_400, 9_000, "tool_use")
        journal.append(ReasonedJournalTests.record, details: JournalDetails(requests: [report]))
        journal.append(ReasonedJournalTests.record, details: JournalDetails())
        let file = try #require(try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first)
        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map {
            try #require(try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any])
        }
        let written = try #require((lines[0]["requests"] as? [[String: Any]])?.first)
        #expect(written["model"] as? String == "claude-sonnet-5-6" && written["totalMs"] as? Int == 2_400 && written["end"] as? String == "tool_use")
        #expect(written["headersMs"] == nil)
        #expect(lines[1]["requests"] == nil)
    }
}
