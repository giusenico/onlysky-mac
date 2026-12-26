// A pending mode switch can be cancelled from the settings («Annulla il cambio»).
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@Suite("Mode switch: cancel")
@MainActor
struct ModeSwitchTests {
    @Test("The pending line offers «Annulla il cambio», which goes back to the running mode")
    func revertTarget() {
        let pending = ModeDisplay(running: .dryRun, desired: .act)
        #expect(pending.revertMode == .dryRun)
        #expect(ModeDisplay.cancelSwitchTitle == "Annulla il cambio")
        #expect(ModeDisplay.pendingSwitchText == "Cambio di modalità in sospeso")
        #expect(ModeDisplay(running: .act, desired: .act).revertMode == nil)
    }

    @Test("Cancelled during the short debounce: nothing is rebuilt, the pending line goes")
    func cancelDuringDebounce() throws {
        let harness = CoordinatorHarness()
        harness.coordinator.launch()
        harness.settings.confirmActAfterExplanation()
        let revert = try #require(harness.coordinator.modeStatus.display.revertMode)
        _ = harness.settings.requestMode(revert)
        harness.scheduler.advance(by: 1)
        #expect(harness.sessions.count == 1)
        #expect(harness.coordinator.modeStatus.display.selected == .dryRun)
        #expect(harness.coordinator.modeStatus.display.pending == nil)
    }
}
