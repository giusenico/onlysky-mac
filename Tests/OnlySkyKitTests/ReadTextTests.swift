// The planner's `read_text` (`SessionPlannerHost.readText`): the whole text of the window in front, under the rules of a screenshot.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("The planner reads a window whole")
struct ReadTextTests {
    private static let page = WindowText(text: "Prima riga\nUltima riga", isComplete: true)

    private func run(
        _ steps: [FakePlanner.Step], reader: FakeReader = FakeReader(WebSample.snapshot()), text: WindowText? = page, mode: ExecutionMode = .act
    ) async -> (harness: Harness, planner: FakePlanner, reader: FakeReader) {
        reader.text.withLock { $0 = text }
        let planner = FakePlanner(steps, outcome: .done(summary: "Letto."))
        let harness = visionHarness(mode: mode, planner: planner, reader: reader, profile: .relaxed)
        await harness.run(Sample.modelUtterance)
        return (harness, planner, reader)
    }

    @Test("The text of the app just judged, with nothing captured for it, and a line in the journal that says how much, not what")
    func reads() async throws {
        let (harness, planner, reader) = await run([.read])
        #expect(planner.texts == [PlannerText(text: Self.page.text, isComplete: true)])
        #expect(reader.textAsked.current == [WebSample.snapshot().bundleID])
        let record = try #require(harness.journal.records.first)
        #expect(record.actions == ["read_text"])
        #expect(record.outcomes == ["ok: 22 caratteri"])
        #expect(record.error == nil)
    }

    @Test("A window that gives none: the planner is told so, and the turn goes on")
    func none() async throws {
        let (harness, planner, _) = await run([.read], text: nil)
        #expect(planner.texts == [nil])
        #expect(harness.journal.records.first?.outcomes == ["nessun testo"])
        #expect(harness.events.spoken.last == "Letto.")
    }

    @Test("An excluded app in front: nothing is read, and the turn ends as for a screenshot")
    func excluded() async throws {
        let excluded = try #require(SafetyPolicy().excludedBundleIDs.first)
        let reader = FakeReader { index in index == 0 ? WebSample.snapshot() : Sample.snapshot(app: "Portachiavi", bundleID: excluded) }
        let (harness, planner, _) = await run([.read, .read], reader: reader)
        #expect(planner.texts.isEmpty)
        #expect(reader.textAsked.current.isEmpty)
        #expect(harness.journal.records.first?.error != nil)
    }

    @Test("It is no look at the screen: an action chosen on the last screenshot is still judged against that one")
    func noLook() async throws {
        let other = PlannerSample.snapshot(app: "Note", bundleID: "com.apple.Notes")
        let switched = Locked(false)
        let reader = FakeReader { _ in switched.current ? other : WebSample.snapshot() }
        let (_, planner, _) = await run([.capture, .call { switched.withLock { $0 = true } }, .read, .perform(WebSample.point)], reader: reader)
        #expect(planner.results == [.performed(.staleTarget)])
    }
}
