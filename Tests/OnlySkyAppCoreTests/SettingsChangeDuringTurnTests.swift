// A settings change while a turn runs: the turn ends with Kit's written line («Impostazioni cambiate: mi
// fermo.»), the line reaches the bar and can be read, and only then does the new session show anything. A
// session that never finishes cannot hold the new one back for longer than `farewellLimit`. Quitting is not
// a settings change: nothing is shown.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

/// What the host sees, in order: events, session swaps and notices.
private enum Seen: Equatable {
    case event(SessionEvent)
    case shown(ExecutionMode)
    case notice(String)
}

@MainActor
private final class Host {
    let harness: CoordinatorHarness
    let scheduler: ManualScheduler
    private(set) var seen: [Seen] = []

    var coordinator: SessionCoordinator { harness.coordinator }
    var sessions: [FakeSession] { harness.sessions }
    var settings: SettingsModel { harness.settings }
    var events: [SessionEvent] {
        seen.compactMap { if case .event(let event) = $0 { event } else { nil } }
    }
    var notices: [String] {
        seen.compactMap { if case .notice(let text) = $0 { text } else { nil } }
    }

    init(approval: ApprovalModel? = nil, scheduler: ManualScheduler? = nil) {
        let scheduler = scheduler ?? ManualScheduler()
        self.scheduler = scheduler
        harness = CoordinatorHarness(scheduler: scheduler, approval: approval)
        coordinator.onEvent = { [weak self] in self?.seen.append(.event($0)) }
        coordinator.onSessionShown = { [weak self] in self?.seen.append(.shown($0.mode)) }
        coordinator.onNotice = { [weak self] in self?.seen.append(.notice($0)) }
        coordinator.launch()
    }

    /// Session `index` is in the middle of a turn, and the host has seen it.
    func startTurn(_ index: Int = 0) async {
        sessions[index].emit(.heard("apri Mail"))
        sessions[index].emit(.state(.thinking))
        _ = await eventually { self.events.last == .state(.thinking) }
        sessions[index].farewell = Host.farewell
    }

    func debounce() { scheduler.advance(by: SessionCoordinator.rebuildDelay) }

    static let line = SessionEvent.spoke(Session.settingsChangedLine)
    /// What Kit's `stopForSettingsChange()` still sends while the cut turn ends.
    static let farewell: [SessionEvent] = [line, .state(.idle), .finished(Sample.record)]
}

private final class ReadyListeningModel: ListeningModelPreparing {
    var isModelOnDisk: Bool { true }
    var downloadDescription: String { "" }
    func prepare() async throws {}
}

@Suite("A settings change during a turn")
@MainActor
struct SettingsChangeDuringTurnTests {
    /// Each way a settings change replaces the session: debounced, at once (less permissive), key saved.
    enum Change: CaseIterable {
        case permissive, restrictive, key

        @MainActor fileprivate func apply(to host: Host) {
            switch self {
            case .permissive:
                host.settings.setMaxSeconds(480)
                host.debounce()
            case .restrictive:
                host.settings.setMaxSeconds(30)
            case .key:
                host.coordinator.rebuild()
            }
        }
    }

    @Test("The turn ends through stopForSettingsChange, its line reaches the host, then the new session shows", arguments: Change.allCases)
    func lineReachesTheHost(_ change: Change) async throws {
        let host = Host()
        await host.startTurn()
        change.apply(to: host)
        try #require(host.sessions.count == 2)
        // Never `cancel()` first: Kit keeps the first reason, and the line would be the generic one.
        #expect(host.sessions[0].settingsStops == 1)
        #expect(host.sessions[0].cancels == 0)
        #expect(host.sessions[0].shutdowns == 0)
        #expect(host.coordinator.session === host.sessions[1])

        host.sessions[1].emit(.voice(.ready))   // at once, before the old one's last words were delivered
        #expect(await eventually { host.events.last == .voice(.ready) })
        #expect(host.seen == [
            .shown(.dryRun), .event(.heard("apri Mail")), .event(.state(.thinking)),
            .event(Host.line), .event(.state(.idle)), .event(.finished(Sample.record)),
            .shown(.dryRun), .event(.voice(.ready)),
        ])
        #expect(host.notices.isEmpty)
        #expect(host.scheduler.pendingCount == 0)
    }

    @Test("On the bar: the line is there after the swap, for its whole reading time, whatever the new session reports")
    func lineStaysOnTheBar() async throws {
        let host = Host()
        let bar = BarModel(scheduler: host.scheduler)
        var swaps = 0
        host.coordinator.onEvent = { bar.apply($0) }
        // As `AppComposition` does.
        host.coordinator.onSessionShown = { configuration in
            swaps += 1
            bar.sessionReplaced()
            bar.mode = configuration.mode
        }
        bar.mode = .act
        host.sessions[0].emit(.heard("apri Mail"))
        host.sessions[0].emit(.state(.acting))
        #expect(await eventually { bar.state.session == .acting })
        #expect(bar.display == nil)
        host.sessions[0].farewell = Host.farewell
        host.settings.setMaxSeconds(30)
        host.sessions[1].emit(.voice(.ready))
        #expect(await eventually { bar.state.voice == .ready })
        #expect(swaps == 1)
        #expect(bar.mode == .dryRun)
        #expect(bar.state.session == .idle)
        #expect(bar.display?.content.text == "Impostazioni cambiate: mi fermo.")

        let reading = BarModel.readingTime(for: Session.settingsChangedLine)
        host.scheduler.advance(by: reading - 0.1)
        #expect(bar.display?.content.text == "Impostazioni cambiate: mi fermo.")
        host.scheduler.advance(by: 0.2)
        #expect(bar.display == nil)
    }

    @Test("A stuck session: the new one waits `farewellLimit`, no more; the host says the line itself; nothing of the old one after")
    func stuckSession() async throws {
        let host = Host()
        await host.startTurn()
        host.sessions[0].farewell = []
        host.sessions[0].neverFinishes = true
        host.settings.setMaxSeconds(30)
        try #require(host.sessions.count == 2)
        host.sessions[1].emit(.voice(.ready))
        host.scheduler.advance(by: SessionCoordinator.farewellLimit - 0.01)
        host.sessions[0].emit(.performed(.press(1), .ok))      // still its own words
        #expect(await eventually { host.events.last == .performed(.press(1), .ok) })
        #expect(!host.events.contains(.voice(.ready)))

        host.scheduler.advance(by: 0.01)
        host.sessions[0].emit(Host.line)                       // too late
        #expect(await eventually { host.events.last == .voice(.ready) })
        host.sessions[0].emit(.state(.acting))
        host.sessions[1].emit(.heard("ciao"))
        #expect(await eventually { host.events.last == .heard("ciao") })
        #expect(!host.events.contains(Host.line))
        #expect(!host.events.contains(.state(.acting)))
        #expect(host.notices == [Session.settingsChangedLine])
        #expect(Array(host.seen.suffix(4)) == [
            .shown(.dryRun), .notice(Session.settingsChangedLine), .event(.voice(.ready)), .event(.heard("ciao")),
        ])
    }

    @Test("Stuck after its line: the line is not said twice")
    func stuckAfterTheLine() async {
        let host = Host()
        await host.startTurn()
        host.sessions[0].neverFinishes = true
        host.settings.setMaxSeconds(30)
        #expect(await eventually { host.events.contains(Host.line) })
        host.scheduler.advance(by: SessionCoordinator.farewellLimit)
        host.sessions[1].emit(.voice(.ready))
        #expect(await eventually { host.events.last == .voice(.ready) })
        #expect(host.notices.isEmpty)
    }

    @Test("At rest nothing is said, and the new session shows without any wait")
    func atRest() async {
        let host = Host()
        host.settings.setMaxSeconds(30)
        host.sessions[1].emit(.voice(.ready))
        #expect(await eventually { host.events == [.voice(.ready)] })
        #expect(host.seen == [.shown(.dryRun), .shown(.dryRun), .event(.voice(.ready))])
        #expect(host.scheduler.pendingCount == 0)
    }

    @Test("Two changes in a row: each session's words in order, never mixed")
    func twoChanges() async throws {
        let host = Host()
        await host.startTurn()
        host.settings.setMaxSeconds(60)
        host.sessions[1].emit(.heard("due"))
        host.settings.setMaxSeconds(30)
        try #require(host.sessions.count == 3)
        host.sessions[2].emit(.heard("tre"))
        #expect(await eventually { host.events.last == .heard("tre") })
        #expect(host.seen.suffix(7) == [
            .event(Host.line), .event(.state(.idle)), .event(.finished(Sample.record)),
            .shown(.dryRun), .event(.heard("due")), .shown(.dryRun), .event(.heard("tre")),
        ])
        #expect(host.scheduler.pendingCount == 0)
    }

    @Test("A turn and a background task cut together: one notice with both, after the line")
    func turnAndBackground() async {
        let host = Host()
        await host.startTurn()
        host.sessions[0].hasBackgroundTask = true
        host.settings.setMaxSeconds(30)
        #expect(await eventually { !host.notices.isEmpty })
        #expect(host.notices == ["Impostazioni cambiate: mi fermo. Interrotto anche il compito in background."])
        #expect(host.seen.suffix(5) == [
            .event(Host.line), .event(.state(.idle)), .event(.finished(Sample.record)),
            .shown(.dryRun), .notice(SessionCoordinator.turnAndBackgroundInterruptedNotice),
        ])
    }

    @Test("What the old session says about its own microphone or voice is not passed on: continuous listening comes back by itself")
    func microphoneBelongsToTheNewSession() async throws {
        let host = Host()
        await host.startTurn()
        host.sessions[0].farewell = [.continuousListening(.off), .voice(.preparing)] + Host.farewell
        host.settings.setMaxSeconds(30)
        host.sessions[1].emit(.continuousListening(.off))
        #expect(await eventually { host.events.last == .continuousListening(.off) })
        #expect(host.events.filter { $0 == .continuousListening(.off) }.count == 1)
        #expect(!host.events.contains(.voice(.preparing)))
        #expect(host.events.contains(Host.line))
    }

    @Test("Continuous listening on: a settings change mid-turn gives it back to the new session (wired as in the app)")
    func continuousListeningComesBack() async throws {
        let host = Host()
        let store = freshStore()
        store.set(true, forKey: PreferenceKey.continuousListeningExplainedNow)
        let continuous = ContinuousListeningModel(store: store, preparer: ReadyListeningModel(), scheduler: host.scheduler) { [weak host] in
            host?.coordinator.session
        }
        var events: [SessionEvent] = []
        host.coordinator.onEvent = { event in
            events.append(event)
            if case .continuousListening(let status) = event { continuous.apply(ListeningSwitchStatus(status)) }
            if case .voice(let voice) = event { continuous.voiceChanged(voice) }
        }
        host.coordinator.onSessionShown = { [weak host] _ in continuous.sessionBuiltIfNew(buildCount: host?.coordinator.buildCount ?? 0) }
        continuous.requestOn()
        #expect(await eventually { continuous.status == .on })

        host.sessions[0].farewell = [.continuousListening(.off)] + Host.farewell
        host.settings.setMaxSeconds(30)
        try #require(host.sessions.count == 2)
        #expect(await eventually { continuous.status == .starting })
        host.sessions[1].emit(.voice(.ready))
        #expect(await eventually { host.sessions[1].continuousCalls == [true] && continuous.status == .on })
        #expect(events.contains(Host.line))
    }

    @Test("A switch to Azione that waited for a background task never covers the line of a turn it cuts")
    func activationNoticeNeverCoversTheLine() async {
        let host = Host()
        await host.startTurn()
        host.sessions[0].hasBackgroundTask = true
        host.settings.confirmActAfterExplanation()
        host.debounce()
        host.sessions[0].hasBackgroundTask = false
        host.sessions[0].emit(.state(.idle))
        #expect(await eventually { host.seen.last == .shown(.act) })
        #expect(host.events.contains(Host.line))
        #expect(host.notices == [SessionCoordinator.rebuildDeferredNotice])
    }

    @Test("The old session resting idle does not end the new one's wait for its background task")
    func retiredIdleIsNotTheNewSessions() async throws {
        let host = Host()
        await host.startTurn()
        host.sessions[0].farewell = []
        host.sessions[0].neverFinishes = true
        host.settings.setMaxSeconds(30)
        try #require(host.sessions.count == 2)
        host.sessions[1].hasBackgroundTask = true
        host.settings.setMaxSeconds(240)
        host.debounce()
        #expect(host.coordinator.isWaitingForBackgroundTask)
        host.sessions[1].hasBackgroundTask = false
        host.sessions[0].emit(.state(.idle))
        #expect(await eventually { host.events.last == .state(.idle) })
        #expect(host.sessions.count == 2)
        host.scheduler.advance(by: SessionCoordinator.farewellLimit)
        host.sessions[1].emit(.state(.idle))
        #expect(await eventually { host.sessions.count == 3 })
    }

    @Test("A pending approval: the session stops first, then the panel goes and the request is denied")
    func pendingApproval() async {
        let scheduler = ManualScheduler()
        let approval = ApprovalModel(scheduler: scheduler, uptime: { scheduler.uptime })
        let host = Host(approval: approval, scheduler: scheduler)
        let answer = Task { @MainActor in await approval.request(Sample.request) }
        #expect(await eventually { approval.prompt != nil })
        var pendingAtStop: Bool?
        host.sessions[0].onStop = { pendingAtStop = approval.isPending }
        host.settings.setMaxSeconds(30)
        #expect(pendingAtStop == true)
        #expect(approval.prompt == nil)
        #expect(await answer.value == false)
    }

    @Test("The live board goes over to the new session, if there is one")
    func board() async {
        let host = Host()
        var diagram = BoardDiagram()
        _ = diagram.apply(BoardEdit(line: "node a start Uno")!)
        let board = BoardStatus(diagram: diagram, phase: .drawing)
        host.sessions[0].openBoard = board
        host.settings.setMaxSeconds(30)
        host.debounce()
        #expect(host.sessions.count == 2 && host.sessions[1].openBoard == board)
        host.sessions[1].openBoard = nil
        host.settings.setMaxSeconds(36)
        host.debounce()
        #expect(host.sessions.count == 3 && host.sessions[2].openBoard == nil)
    }

    @Test("Quitting is not a settings change: a plain shutdown, and nothing more is shown")
    func quit() async {
        let host = Host()
        await host.startTurn()
        let before = host.seen
        host.coordinator.shutdown()
        #expect(host.sessions[0].shutdowns == 1)
        #expect(host.sessions[0].settingsStops == 0)
        host.sessions[0].emit(Host.line)
        try? await Task.sleep(for: .milliseconds(20))
        #expect(host.seen == before)
        #expect(host.scheduler.pendingCount == 0)
    }

    @Test("Quitting while an old session is still ending: neither says anything more")
    func quitDuringTheFarewell() async {
        let host = Host()
        await host.startTurn()
        host.sessions[0].farewell = []
        host.sessions[0].neverFinishes = true
        host.settings.setMaxSeconds(30)
        let before = host.seen
        host.coordinator.shutdown()
        host.sessions[0].emit(Host.line)
        host.sessions[1].emit(.voice(.ready))
        host.scheduler.advance(by: SessionCoordinator.farewellLimit)
        try? await Task.sleep(for: .milliseconds(20))
        #expect(host.seen == before)
        #expect(host.sessions[1].shutdowns == 1)
    }

    @Test("«Ferma» stays Kit's cancel: same session, no line of ours")
    func stopTurn() async {
        let host = Host()
        await host.startTurn()
        host.coordinator.cancelTurn()
        #expect(host.sessions.count == 1)
        #expect(host.sessions[0].cancels == 1)
        #expect(host.sessions[0].settingsStops == 0)
    }
}
