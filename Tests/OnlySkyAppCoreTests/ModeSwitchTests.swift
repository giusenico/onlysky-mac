// A pending mode switch can be cancelled from the settings («Annulla il cambio»), and when a switch that
// waited for a background task finally makes the session «agisci», the bar says so at that moment.
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@Suite("Mode switch: cancel and activation notice")
@MainActor
struct ModeSwitchTests {
    @Test("The pending line offers «Annulla il cambio», which goes back to the running mode")
    func revertTarget() {
        let pending = ModeDisplay(running: .dryRun, desired: .act, waitingForBackgroundTask: true)
        #expect(pending.revertMode == .dryRun)
        #expect(ModeDisplay.cancelSwitchTitle == "Annulla il cambio")
        #expect(ModeDisplay.pendingSwitchText == "Cambio di modalità in sospeso")
        #expect(ModeDisplay(running: .act, desired: .act, waitingForBackgroundTask: false).revertMode == nil)
    }

    @Test("Cancelling a waiting switch: nothing is rebuilt, the pending line goes")
    func cancelWaitingSwitch() throws {
        let harness = CoordinatorHarness()
        harness.coordinator.launch()
        harness.sessions[0].hasBackgroundTask = true
        harness.settings.confirmActAfterExplanation()
        harness.scheduler.advance(by: SessionCoordinator.rebuildDelay)
        let revert = try #require(harness.coordinator.modeStatus.display.revertMode)
        #expect(harness.settings.requestMode(revert) == .applied)
        #expect(harness.coordinator.modeStatus.display.pending == nil)
        #expect(!harness.coordinator.isWaitingForBackgroundTask)
        harness.sessions[0].hasBackgroundTask = false
        harness.sessions[0].emit(.state(.idle))
        harness.scheduler.advance(by: 1)
        #expect(harness.sessions.count == 1)
    }

    @Test("Cancelling during the short debounce works the same way")
    func cancelDuringDebounce() throws {
        let harness = CoordinatorHarness()
        harness.coordinator.launch()
        harness.settings.confirmActAfterExplanation()
        let revert = try #require(harness.coordinator.modeStatus.display.revertMode)
        _ = harness.settings.requestMode(revert)
        harness.scheduler.advance(by: 1)
        #expect(harness.sessions.count == 1)
        #expect(harness.coordinator.modeStatus.display.selected == .dryRun)
    }

    @Test("A switch to agisci that waited for a background task says «Modalità agisci attiva» when it happens")
    func activationNotice() async throws {
        let harness = CoordinatorHarness()
        var notices: [String] = []
        harness.coordinator.onNotice = { notices.append($0) }
        harness.coordinator.launch()
        harness.sessions[0].hasBackgroundTask = true
        harness.settings.confirmActAfterExplanation()
        harness.scheduler.advance(by: SessionCoordinator.rebuildDelay)
        #expect(notices == [SessionCoordinator.rebuildDeferredNotice])
        harness.sessions[0].hasBackgroundTask = false
        harness.sessions[0].emit(.state(.idle))
        try #require(await eventually { harness.sessions.count == 2 })
        #expect(harness.sessions[1].configuration.mode == .act)
        // Said once the replaced session's last events are out.
        #expect(await eventually { notices == [SessionCoordinator.rebuildDeferredNotice, "Modalità Azione attiva"] })
        #expect(SessionCoordinator.actActivatedNotice == "Modalità Azione attiva")
    }

    @Test("No notice for other deferred changes, nor for a switch that only waited for the debounce")
    func noNoticeOtherwise() async throws {
        let harness = CoordinatorHarness()
        var notices: [String] = []
        harness.coordinator.onNotice = { notices.append($0) }
        harness.coordinator.launch()
        harness.settings.confirmActAfterExplanation()
        harness.scheduler.advance(by: SessionCoordinator.rebuildDelay)
        try #require(harness.sessions.count == 2)
        #expect(notices.isEmpty)

        harness.sessions[1].hasBackgroundTask = true
        harness.settings.setMaxSeconds(480)
        harness.scheduler.advance(by: SessionCoordinator.rebuildDelay)
        harness.sessions[1].hasBackgroundTask = false
        harness.sessions[1].emit(.state(.idle))
        try #require(await eventually { harness.sessions.count == 3 })
        #expect(notices == [SessionCoordinator.rebuildDeferredNotice])
    }
}
