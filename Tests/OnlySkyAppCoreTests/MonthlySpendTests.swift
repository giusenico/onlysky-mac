// The monthly API spend cap in the app: the "Spesa" row of the status menu (Italian money,
// bar thresholds, unreadable ledger), the "Tetto mensile ($)" setting (validated, persisted, passed to the
// session; raising it waits for a background task, lowering it is immediate), the figure refreshed after
// every turn, and Kit's 80% warning and 100% refusal shown whole in the bar.
import Combine
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

/// Kit's own texts (`Messages.monthlyWarning` / `monthlyCapReached` / `monthlyLedgerUnreadable`, internal to
/// Kit), as they reach the app.
private enum KitText {
    static let warning = "Attenzione: questo mese ho speso $85.00 di credito API su un tetto mensile di $100.00 (oltre l'80%). "
        + "Al tetto userò solo i comandi istantanei."
    static let capReached = "Raggiunto il tetto mensile di spesa API ($100.12 su $100.00): per questo mese niente modelli. "
        + "I comandi istantanei e i clic sulle etichette funzionano ancora."
    static let unreadable = "Non riesco a leggere il registro della spesa mensile "
        + "(/Users/someone/Library/Application Support/OnlySky/usage/2026-12.json): per sicurezza non uso i modelli "
        + "finché non lo sistemi o lo sposti. I comandi istantanei funzionano ancora."
}

private func spend(_ spent: Double, cap: Double = 100, unreadable: String? = nil) -> MonthlySpend {
    MonthlySpend(month: "2026-12", spentUSD: spent, capUSD: cap, unreadable: unreadable)
}

@Suite("Monthly spend: menu row")
struct SpendPresentationTests {
    @Test("Dollars with the Italian decimal comma and dot grouping; the cap without cents when whole")
    func formatting() {
        #expect(SpendPresentation.dollars(0) == "$0,00")
        #expect(SpendPresentation.dollars(12.3) == "$12,30")
        #expect(SpendPresentation.dollars(7.456) == "$7,46")
        #expect(SpendPresentation.dollars(1234.5) == "$1.234,50")
        #expect(SpendPresentation.dollars(99.999) == "$100,00")
        #expect(SpendPresentation.dollars(-3) == "$0,00")
        #expect(SpendPresentation.dollars(.nan) == "$0,00")
        #expect(SpendPresentation.capText(100) == "$100")
        #expect(SpendPresentation.capText(12.5) == "$12,50")
        #expect(SpendPresentation.capText(1000) == "$1.000")
    }

    @Test("«Questo mese: $X,XX di $CAP» under the «Spesa» heading")
    func title() {
        #expect(SpendPresentation.sectionTitle == "Spesa")
        #expect(SpendPresentation(spend(12.3)).title == "Questo mese: $12,30 di $100")
        #expect(SpendPresentation(spend(0, cap: 250.5)).title == "Questo mese: $0,00 di $250,50")
    }

    @Test("Bar: normal below 80%, amber from 80%, red at 100% with «Limite mensile raggiunto: funzionano solo i comandi locali»")
    func thresholds() {
        let below = SpendPresentation(spend(79.99))
        #expect(below.level == .normal)
        #expect(below.detail == nil)
        #expect(abs(below.fraction - 0.7999) < 1e-9)
        let warning = SpendPresentation(spend(80))
        #expect(warning.level == .warning)
        #expect(warning.detail == "Oltre l'80% del tetto mensile")
        #expect(SpendPresentation(spend(99.99)).level == .warning)
        let reached = SpendPresentation(spend(100))
        #expect(reached.level == .reached)
        #expect(reached.detail == "Limite mensile raggiunto: funzionano solo i comandi locali")
        #expect(reached.fraction == 1)
        let over = SpendPresentation(spend(150))
        #expect(over.level == .reached)
        #expect(over.fraction == 1)
        #expect(over.title == "Questo mese: $150,00 di $100")
        #expect(SpendPresentation.warningFraction == MonthlySpend.warningFraction)
    }

    @Test("Unreadable ledger: «Registro della spesa illeggibile», the ledger folder, Kit's message as tooltip, empty bar")
    func unreadable() {
        let row = SpendPresentation(spend(0, unreadable: KitText.unreadable))
        #expect(row.level == .unreadable)
        #expect(row.title == "Registro della spesa illeggibile")
        #expect(row.detail == "~/Library/Application Support/OnlySky/usage/")
        #expect(row.toolTip == KitText.unreadable)
        #expect(row.fraction == 0)
        #expect(SpendPresentation(spend(12)).toolTip == nil)
    }

    @Test("Accessible text: the title and the line under the bar, so the state never depends on colour alone")
    func accessibility() {
        #expect(SpendPresentation(spend(100)).accessibilityText == "Spesa. Questo mese: $100,00 di $100. Limite mensile raggiunto: funzionano solo i comandi locali")
        #expect(SpendPresentation(spend(1)).accessibilityText == "Spesa. Questo mese: $1,00 di $100")
    }
}

@Suite("Monthly cap setting")
@MainActor
struct MonthlyCapSettingTests {
    @Test("Default: Kit's MonthlySpend.defaultCapUSD; range 1…1000")
    func defaults() {
        let settings = SettingsModel(store: freshStore())
        #expect(settings.monthlyCapUSD == MonthlySpend.defaultCapUSD)
        #expect(SettingsModel.monthlyCapRange == 1...1000)
        #expect(settings.configuration.monthlyCapUSD == MonthlySpend.defaultCapUSD)
    }

    @Test("A valid value is stored (to the cent) and reaches the configuration; an invalid one is refused and changes nothing")
    func validation() {
        let store = freshStore()
        let settings = SettingsModel(store: store)
        var changes = 0
        let subscription = settings.changes.sink { changes += 1 }
        #expect(settings.setMonthlyCap(250))
        #expect(settings.monthlyCapUSD == 250)
        #expect(store.object(forKey: PreferenceKey.monthlyCapUSD) as? Double == 250)
        #expect(settings.configuration.monthlyCapUSD == 250)
        #expect(changes == 1)
        #expect(settings.setMonthlyCap(12.3456))
        #expect(settings.monthlyCapUSD == 12.35)
        #expect(settings.setMonthlyCap(1))
        #expect(settings.setMonthlyCap(1000))
        #expect(changes == 4)
        #expect(settings.setMonthlyCap(1000))      // unchanged: accepted, no change event
        #expect(changes == 4)
        for invalid in [0.99, 0, -5, 1000.01, 5000, Double.nan, Double.infinity] {
            #expect(!settings.setMonthlyCap(invalid), "\(invalid) accepted")
        }
        #expect(settings.monthlyCapUSD == 1000)
        #expect(changes == 4)
        subscription.cancel()
    }

    @Test("A stored value outside the range (or not a number) is ignored at launch: the default applies")
    func storedValues() {
        for (stored, expected) in [(42.5 as Any, 42.5), (5000.0 as Any, 100), (0.5 as Any, 100), (Double.nan as Any, 100), ("molto" as Any, 100), (300 as Any, 300)] {
            let store = freshStore()
            store.set(stored, forKey: PreferenceKey.monthlyCapUSD)
            #expect(SettingsModel(store: store).monthlyCapUSD == expected, "stored \(stored)")
        }
    }

    @Test("Lowering the cap is less permissive; raising it is not")
    func permissiveness() {
        let base = SettingsModel(store: freshStore()).configuration
        var lower = base
        lower.monthlyCapUSD = 50
        var higher = base
        higher.monthlyCapUSD = 200
        #expect(lower.isLessPermissive(than: base))
        #expect(!higher.isLessPermissive(than: base))
        #expect(!base.isLessPermissive(than: lower))
    }

    @Test("Hint and refusal texts")
    func texts() {
        #expect(SettingsModel.monthlyCapLabel == "Tetto mensile ($)")
        #expect(SettingsModel.monthlyCapRejectedText == "Valore non valido: scegli un tetto da 1 a 1000 $")
    }
}

@Suite("Monthly cap: session")
@MainActor
struct MonthlyCapSessionTests {
    @Test("The cap reaches the session; raising it waits for a background task, lowering it applies at once")
    func raiseDeferredLowerImmediate() async throws {
        let harness = CoordinatorHarness()
        var notices: [String] = []
        harness.coordinator.onNotice = { notices.append($0) }
        harness.coordinator.launch()
        #expect(harness.sessions[0].configuration.monthlyCapUSD == MonthlySpend.defaultCapUSD)

        harness.sessions[0].hasBackgroundTask = true
        #expect(harness.settings.setMonthlyCap(300))           // more permissive: waits
        harness.scheduler.advance(by: SessionCoordinator.rebuildDelay)
        #expect(harness.sessions.count == 1)
        #expect(harness.coordinator.isWaitingForBackgroundTask)
        #expect(notices == [SessionCoordinator.rebuildDeferredNotice])
        harness.sessions[0].hasBackgroundTask = false
        harness.sessions[0].emit(.state(.idle))
        try #require(await eventually { harness.sessions.count == 2 })
        #expect(harness.sessions[1].configuration.monthlyCapUSD == 300)

        harness.sessions[1].hasBackgroundTask = true
        #expect(harness.settings.setMonthlyCap(20))            // less permissive: at once, the task stops
        try #require(harness.sessions.count == 3)
        #expect(harness.sessions[1].settingsStops == 1)
        #expect(harness.sessions[2].configuration.monthlyCapUSD == 20)
        #expect(await eventually { notices == [SessionCoordinator.rebuildDeferredNotice, SessionCoordinator.backgroundInterruptedNotice] })
    }

    @Test("Without a background task raising the cap is only debounced")
    func raiseDebounced() throws {
        let harness = CoordinatorHarness()
        harness.coordinator.launch()
        _ = harness.settings.setMonthlyCap(150)
        #expect(harness.sessions.count == 1)
        harness.scheduler.advance(by: SessionCoordinator.rebuildDelay)
        try #require(harness.sessions.count == 2)
        #expect(harness.sessions[1].configuration.monthlyCapUSD == 150)
    }

    @Test("The figure: read when the session is built, after every turn, and on request (menu opening)")
    func refresh() async {
        let harness = CoordinatorHarness()
        harness.nextSpend = spend(10)
        harness.coordinator.launch()
        #expect(harness.coordinator.spendStatus.spend == spend(10))
        #expect(harness.coordinator.spendStatus.presentation?.title == "Questo mese: $10,00 di $100")

        harness.sessions[0].monthlySpend = spend(85)
        harness.sessions[0].emit(.finished(Sample.record))
        #expect(await eventually { harness.coordinator.spendStatus.spend == spend(85) })
        #expect(harness.coordinator.spendStatus.presentation?.level == .warning)

        harness.sessions[0].monthlySpend = spend(100)
        harness.coordinator.refreshMonthlySpend()
        #expect(harness.coordinator.spendStatus.presentation?.level == .reached)

        harness.sessions[0].monthlySpend = nil                  // no ledger: no row
        harness.coordinator.refreshMonthlySpend()
        #expect(harness.coordinator.spendStatus.presentation == nil)
    }

    @Test("Other events do not re-read the ledger (it is a file read)")
    func onlyAfterTurns() async {
        let harness = CoordinatorHarness()
        harness.coordinator.launch()
        harness.sessions[0].monthlySpend = spend(50)
        harness.sessions[0].emit(.state(.thinking))
        harness.sessions[0].emit(.spoke("ok"))
        harness.sessions[0].emit(.state(.idle))
        try? await Task.sleep(for: .milliseconds(20))
        #expect(harness.coordinator.spendStatus.spend == nil)
        #expect(harness.sessions[0].monthlySpendReads == 1)    // once, when it was built
    }
}

@Suite("Bar: long session messages")
@MainActor
struct BarLongMessageTests {
    @Test("The 80% warning (a reply) and the 100% refusal or an unreadable ledger (failed) are shown whole")
    func wholeMessages() throws {
        let bar = BarModel(scheduler: ManualScheduler())
        bar.apply(.spoke(KitText.warning))
        #expect(bar.display?.content.text == KitText.warning)
        bar.apply(.failed(KitText.capReached))
        #expect(bar.display?.content.text == KitText.capReached)
        #expect(bar.display?.content.mark == .error)
        bar.apply(.failed(KitText.unreadable))
        #expect(bar.display?.content.text == KitText.unreadable)
        #expect(BarReducer.maxMessage >= 300)
    }

    @Test("A long message stays up long enough to read; a short one lingers as before")
    func lingerScales() {
        let scheduler = ManualScheduler()
        let bar = BarModel(scheduler: scheduler)
        bar.apply(.failed(KitText.unreadable))
        bar.apply(.state(.idle))
        scheduler.advance(by: BarModel.lingerSeconds)
        #expect(bar.display != nil)
        scheduler.advance(by: BarModel.linger(characters: KitText.unreadable.count) - BarModel.lingerSeconds)
        #expect(bar.display == nil)

        let short = BarModel(scheduler: scheduler)
        short.mode = .act
        short.apply(.willPerform(.press(1), frame: nil))
        short.apply(.performed(.press(1), .ok))
        short.apply(.state(.idle))
        scheduler.advance(by: BarModel.lingerSeconds)
        #expect(short.display == nil)
        #expect(BarModel.linger(characters: KitText.warning.count + 10) >= BarModel.lingerSeconds)
    }
}
