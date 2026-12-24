// Onboarding: live permission rows (check-only polling), explicit requests only on a click, the voice model
// never prepared without the explicit action or the stored flag, the session started only with Accessibility.
import Combine
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import OnlySkyPlatform
import Testing
@testable import OnlySkyAppCore

@Suite("Onboarding: permissions")
@MainActor
struct OnboardingPermissionTests {
    private func makeModel() -> (OnboardingModel, FakePermissions, ManualScheduler) {
        let permissions = FakePermissions()
        let scheduler = ManualScheduler()
        let model = OnboardingModel(checker: permissions, requester: permissions, scheduler: scheduler)
        return (model, permissions, scheduler)
    }

    @Test("Three rows: Accessibility, Screen Recording, Microphone, with Italian titles and states")
    func rows() {
        let (model, permissions, _) = makeModel()
        model.refresh()
        #expect(model.rows.map(\.kind) == [.accessibility, .screenRecording, .microphone])
        #expect(model.rows.map(\.title) == ["Accessibilità", "Registrazione schermo", "Microfono"])
        #expect(model.rows.allSatisfy { !$0.isGranted })
        #expect(!model.allGranted)
        permissions.grantAll()
        model.refresh()
        #expect(model.rows.allSatisfy { $0.isGranted && $0.statusText == "concesso" })
        #expect(model.allGranted)
    }

    @Test("Polling every second while visible, only check-only calls; stops when hidden")
    func polling() {
        let (model, permissions, scheduler) = makeModel()
        model.startPolling()
        let afterStart = permissions.statusCalls
        #expect(afterStart >= 1)
        scheduler.advance(by: 1)
        #expect(permissions.statusCalls == afterStart + 1)
        scheduler.advance(by: 3)
        #expect(permissions.statusCalls == afterStart + 4)
        model.stopPolling()
        scheduler.advance(by: 5)
        #expect(permissions.statusCalls == afterStart + 4)
        #expect(permissions.requests.isEmpty)
        #expect(permissions.opened.isEmpty)
    }

    @Test("Polling picks up a grant made in System Settings and reports the change")
    func pollingReportsChanges() {
        let (model, permissions, scheduler) = makeModel()
        var reported: [PermissionStatus] = []
        model.onStatusChange = { reported.append($0) }
        model.startPolling()
        let initial = reported.count
        scheduler.advance(by: 1)
        #expect(reported.count == initial)   // unchanged status: no report
        permissions.set(accessibility: .granted)
        scheduler.advance(by: 1)
        #expect(reported.count == initial + 1)
        #expect(reported.last?.accessibility == .granted)
        model.stopPolling()
    }

    @Test("Actions: a request or System Settings pane only when the user clicks")
    func actions() {
        let (model, permissions, _) = makeModel()
        model.refresh()
        let microphone = model.rows.first { $0.kind == .microphone }
        #expect(microphone?.actions == [.request])   // never asked yet
        let accessibility = model.rows.first { $0.kind == .accessibility }
        #expect(accessibility?.actions == [.request, .openSettings])

        model.perform(.request, for: .microphone)
        model.perform(.openSettings, for: .accessibility)
        #expect(permissions.requests == [.microphone])
        #expect(permissions.opened == [.accessibility])

        permissions.current = PermissionStatus(accessibility: .notGranted, screenRecording: .notGranted, microphone: .denied, inputMonitoring: .notGranted)
        model.refresh()
        #expect(model.rows.first { $0.kind == .microphone }?.actions == [.openSettings])
        permissions.grantAll()
        model.refresh()
        #expect(model.rows.allSatisfy { $0.actions.isEmpty })
    }

    @Test("Refreshing never requests a permission")
    func refreshNeverRequests() {
        let (model, permissions, scheduler) = makeModel()
        for _ in 0..<5 { model.refresh() }
        model.startPolling()
        scheduler.advance(by: 10)
        #expect(permissions.requests.isEmpty)
        #expect(permissions.opened.isEmpty)
    }

    @Test("Shown at launch on first launch or when any of the three permissions is missing")
    func showAtLaunch() {
        let all = PermissionStatus(accessibility: .granted, screenRecording: .granted, microphone: .granted, inputMonitoring: .notGranted)
        let missingMic = PermissionStatus(accessibility: .granted, screenRecording: .granted, microphone: .notDetermined, inputMonitoring: .granted)
        #expect(OnboardingModel.shouldShowAtLaunch(firstLaunch: true, status: all))
        #expect(!OnboardingModel.shouldShowAtLaunch(firstLaunch: false, status: all))
        #expect(OnboardingModel.shouldShowAtLaunch(firstLaunch: false, status: missingMic))
    }

    @Test("System Settings URLs point at the right Privacy panes")
    func settingsURLs() {
        #expect(PermissionKind.accessibility.settingsURL.absoluteString.hasPrefix("x-apple.systempreferences:"))
        #expect(PermissionKind.accessibility.settingsURL.absoluteString.hasSuffix("Privacy_Accessibility"))
        #expect(PermissionKind.screenRecording.settingsURL.absoluteString.hasSuffix("Privacy_ScreenCapture"))
        #expect(PermissionKind.microphone.settingsURL.absoluteString.hasSuffix("Privacy_Microphone"))
    }
}

@Suite("Onboarding: voice model")
@MainActor
struct VoicePreparationTests {
    @Test("First launch: nothing is prepared (no ~480 MB download) without the explicit action")
    func noAutomaticPrepare() async {
        let engine = FakeVoiceEngine()
        let model = VoicePreparationModel(engine: engine, store: freshStore(), isModelCached: { true })
        model.launch()
        try? await Task.sleep(for: .milliseconds(20))
        #expect(engine.prepareCalls == 0)
        #expect(model.phase == .notPrepared)
    }

    @Test("The explicit action prepares, shows progress, then sets the flag")
    func explicitPrepare() async {
        let engine = FakeVoiceEngine()
        let store = freshStore()
        let model = VoicePreparationModel(engine: engine, store: store, isModelCached: { false })
        model.prepareExplicitly()
        #expect(model.phase == .preparing)
        #expect(await eventually { model.phase == .ready })
        #expect(engine.prepareCalls == 1)
        #expect(store.object(forKey: PreferenceKey.voicePrepared) as? Bool == true)
    }

    @Test("With the stored flag and the model on disk, later launches prepare automatically (from cache)")
    func flagPreparesAtLaunch() async {
        let engine = FakeVoiceEngine()
        let store = freshStore()
        store.set(true, forKey: PreferenceKey.voicePrepared)
        let model = VoicePreparationModel(engine: engine, store: store, isModelCached: { true })
        model.launch()
        #expect(await eventually { model.phase == .ready })
        #expect(engine.prepareCalls == 1)
    }

    @Test("Flag set but the model is no longer on disk: no download; the flag is cleared and the button is back")
    func flagWithoutCacheDoesNotDownload() async {
        let engine = FakeVoiceEngine()
        let store = freshStore()
        store.set(true, forKey: PreferenceKey.voicePrepared)
        let model = VoicePreparationModel(engine: engine, store: store, isModelCached: { false })
        model.launch()
        try? await Task.sleep(for: .milliseconds(20))
        #expect(engine.prepareCalls == 0)
        #expect(model.phase == .notPrepared)
        #expect(store.object(forKey: PreferenceKey.voicePrepared) as? Bool != true)
    }

    @Test("A failure shows a readable error, keeps the flag unset, and can be retried")
    func failureThenRetry() async {
        let engine = FakeVoiceEngine()
        engine.failure = FakeVoiceError()
        let store = freshStore()
        let model = VoicePreparationModel(engine: engine, store: store, isModelCached: { false })
        model.prepareExplicitly()
        #expect(await eventually { if case .failed = model.phase { return true } else { return false } })
        if case .failed(let message) = model.phase { #expect(message.contains("rete assente")) }
        #expect(store.object(forKey: PreferenceKey.voicePrepared) as? Bool != true)
        engine.failure = nil
        model.prepareExplicitly()
        #expect(await eventually { model.phase == .ready })
        #expect(engine.prepareCalls == 2)
    }

    @Test("A second click while preparing does not start a second download")
    func noDoublePrepare() async {
        let engine = FakeVoiceEngine()
        let model = VoicePreparationModel(engine: engine, store: freshStore(), isModelCached: { false })
        model.prepareExplicitly()
        model.prepareExplicitly()
        #expect(await eventually { model.phase == .ready })
        #expect(engine.prepareCalls == 1)
    }
}

@Suite("Session coordinator: gating")
@MainActor
struct SessionCoordinatorTests {
    private final class Box {
        var sessions: [FakeSession] = []
    }

    private func makeCoordinator(
        permissions: FakePermissions? = nil,
        engine: FakeVoiceEngine? = nil,
        store: InMemoryPreferences? = nil,
        scheduler: ManualScheduler? = nil,
        approval: ApprovalModel? = nil
    ) -> (SessionCoordinator, Box, SettingsModel, VoicePreparationModel, ManualScheduler) {
        let permissions = permissions ?? FakePermissions()
        let engine = engine ?? FakeVoiceEngine()
        let store = store ?? freshStore()
        let box = Box()
        let scheduler = scheduler ?? ManualScheduler()
        let settings = SettingsModel(store: store)
        let voice = VoicePreparationModel(engine: engine, store: store, isModelCached: { true })
        let coordinator = SessionCoordinator(
            settings: settings, voice: voice, permissions: permissions, scheduler: scheduler, approval: approval
        ) { configuration in
            let session = FakeSession(configuration: configuration)
            box.sessions.append(session)
            return session
        }
        return (coordinator, box, settings, voice, scheduler)
    }

    @Test("A permissive change while a background task runs waits until the session is idle without it (one notice)")
    func permissiveChangeWaitsForBackground() async throws {
        let (coordinator, box, settings, _, scheduler) = makeCoordinator()
        var notices: [String] = []
        coordinator.onNotice = { notices.append($0) }
        coordinator.launch()
        box.sessions[0].hasBackgroundTask = true
        #expect(coordinator.isBackgroundTaskRunning)

        settings.setSpokenReplies(true)
        scheduler.advance(by: SessionCoordinator.rebuildDelay)
        settings.setMaxSeconds(480)
        scheduler.advance(by: SessionCoordinator.rebuildDelay)
        #expect(box.sessions.count == 1)
        #expect(box.sessions[0].settingsStops == 0)
        #expect(coordinator.isWaitingForBackgroundTask)
        #expect(notices == [SessionCoordinator.rebuildDeferredNotice])

        box.sessions[0].emit(.state(.idle))   // idle, but the task still runs (Kit would not say idle; be safe)
        box.sessions[0].emit(.state(.background))
        try? await Task.sleep(for: .milliseconds(20))
        #expect(box.sessions.count == 1)

        box.sessions[0].hasBackgroundTask = false   // the task ended…
        box.sessions[0].emit(.state(.idle))         // …and the session rests idle
        #expect(await eventually { box.sessions.count == 2 })
        #expect(box.sessions[0].settingsStops == 1)
        #expect(box.sessions[1].configuration.spokenReplies == true)
        #expect(box.sessions[1].configuration.limits.maxSeconds == 480)
        #expect(!coordinator.isWaitingForBackgroundTask)
        #expect(notices == [SessionCoordinator.rebuildDeferredNotice])
    }

    @Test("A background task under a running turn (state is not .background) is still seen: Kit's hasBackgroundTask decides")
    func backgroundUnderATurn() async throws {
        let (coordinator, box, settings, _, scheduler) = makeCoordinator()
        var notices: [String] = []
        coordinator.onNotice = { notices.append($0) }
        coordinator.launch()
        box.sessions[0].emit(.state(.thinking))   // a new turn on top of the task
        box.sessions[0].hasBackgroundTask = true

        settings.setMaxSeconds(480)   // permissive: waits
        scheduler.advance(by: SessionCoordinator.rebuildDelay)
        #expect(box.sessions.count == 1)
        #expect(notices == [SessionCoordinator.rebuildDeferredNotice])

        box.sessions[0].hasBackgroundTask = false   // the task ended while the turn still runs
        box.sessions[0].emit(.state(.acting))
        try? await Task.sleep(for: .milliseconds(20))
        #expect(box.sessions.count == 1)           // the user's turn is not cut short
        box.sessions[0].emit(.state(.idle))
        #expect(await eventually { box.sessions.count == 2 })

        box.sessions[1].emit(.state(.thinking))
        box.sessions[1].hasBackgroundTask = true
        settings.setMaxSeconds(30)     // restrictive: at once, and the bar says the task was stopped
        try #require(box.sessions.count == 3)
        // Said once the old session has finished, never under its last words.
        #expect(await eventually { notices == [SessionCoordinator.rebuildDeferredNotice, SessionCoordinator.backgroundInterruptedNotice] })
    }

    @Test("A restrictive change or a key change while a background task runs rebuilds at once and says the task was stopped")
    func immediateRebuildStopsBackground() async throws {
        let (coordinator, box, settings, _, _) = makeCoordinator()
        var notices: [String] = []
        coordinator.onNotice = { notices.append($0) }
        coordinator.launch()
        box.sessions[0].hasBackgroundTask = true
        settings.setMaxSeconds(30)
        try #require(box.sessions.count == 2)
        #expect(await eventually { notices == [SessionCoordinator.backgroundInterruptedNotice] })
        #expect(SessionCoordinator.backgroundInterruptedNotice == "Compito in background interrotto dal cambio di impostazioni")
        #expect(!coordinator.isBackgroundTaskRunning)

        box.sessions[1].hasBackgroundTask = true
        coordinator.rebuild()   // key saved or removed
        #expect(box.sessions.count == 3)
        #expect(await eventually {
            notices == [SessionCoordinator.backgroundInterruptedNotice, SessionCoordinator.backgroundInterruptedNotice]
        })
    }

    @Test("Without a background task: no notice, debounced or immediate as usual")
    func noBackgroundNoNotice() {
        let (coordinator, box, settings, _, scheduler) = makeCoordinator()
        var notices: [String] = []
        coordinator.onNotice = { notices.append($0) }
        coordinator.launch()
        settings.setMaxSeconds(480)
        scheduler.advance(by: SessionCoordinator.rebuildDelay)
        #expect(box.sessions.count == 2)
        settings.setMaxSeconds(30)
        #expect(box.sessions.count == 3)
        #expect(notices.isEmpty)
    }

    @Test("Exclusions: adding an app rebuilds at once (the capturer gets the new set); removing one is permissive and waits for a background task")
    func exclusionsRebuild() async throws {
        let (coordinator, box, settings, _, scheduler) = makeCoordinator()
        coordinator.launch()
        settings.addExcluded("com.example.bank")
        try #require(box.sessions.count == 2)
        #expect(box.sessions[1].configuration.policy.excludedBundleIDs.contains("com.example.bank"))
        #expect(coordinator.configuration?.excludedBundleIDs.contains("com.example.bank") == true)

        box.sessions[1].hasBackgroundTask = true
        settings.removeExcluded("com.example.bank")
        scheduler.advance(by: SessionCoordinator.rebuildDelay)
        #expect(box.sessions.count == 2)
        #expect(coordinator.isWaitingForBackgroundTask)
        box.sessions[1].hasBackgroundTask = false
        box.sessions[1].emit(.state(.idle))
        #expect(await eventually { box.sessions.count == 3 })
        #expect(!box.sessions[2].configuration.policy.excludedBundleIDs.contains("com.example.bank"))

        settings.removeExcluded("com.example.bank")   // nothing to remove: no rebuild
        scheduler.advance(by: 1)
        #expect(box.sessions.count == 3)
    }

    @Test("Mode shown = the running session's; a dry-run → agisci switch waiting for a background task is shown as pending")
    func modeShownIsRunning() async throws {
        let (coordinator, box, settings, _, scheduler) = makeCoordinator()
        var statusChanges = 0
        coordinator.onStatusChange = { statusChanges += 1 }
        coordinator.launch()
        #expect(coordinator.modeStatus.display == ModeDisplay(running: .dryRun, desired: .dryRun, waitingForBackgroundTask: false))

        box.sessions[0].hasBackgroundTask = true
        settings.confirmActAfterExplanation()
        #expect(coordinator.modeStatus.display.selected == .dryRun)
        #expect(coordinator.modeStatus.display.pending == .act)
        #expect(coordinator.modeStatus.display.pendingTitle(for: .act) == "Azione — in attivazione…")
        let before = statusChanges
        scheduler.advance(by: SessionCoordinator.rebuildDelay)
        #expect(statusChanges > before)
        #expect(coordinator.modeStatus.display.selected == .dryRun)
        #expect(coordinator.modeStatus.display.pendingTitle(for: .act) == "Azione — attivo al termine del compito in background")
        #expect(coordinator.modeStatus.display.pendingTitle(for: .dryRun) == nil)

        box.sessions[0].hasBackgroundTask = false
        box.sessions[0].emit(.state(.idle))
        #expect(await eventually { coordinator.modeStatus.display.selected == .act })
        #expect(coordinator.modeStatus.display.pending == nil)
        #expect(box.sessions.count == 2)
    }

    @Test("Switching back to the running mode while a switch waits cancels the wait")
    func switchBackCancelsWait() {
        let (coordinator, box, settings, _, scheduler) = makeCoordinator()
        coordinator.launch()
        box.sessions[0].hasBackgroundTask = true
        settings.confirmActAfterExplanation()
        scheduler.advance(by: SessionCoordinator.rebuildDelay)
        #expect(coordinator.isWaitingForBackgroundTask)
        _ = settings.requestMode(.dryRun)   // back to what is running: nothing to rebuild
        #expect(!coordinator.isWaitingForBackgroundTask)
        #expect(coordinator.modeStatus.display.pending == nil)
        #expect(box.sessions.count == 1)
        #expect(box.sessions[0].settingsStops == 0)
    }

    @Test("A less permissive change (agisci → dry-run, lower limit, new exclusion) applies at once and stops the turn")
    func restrictiveChangesAreImmediate() async throws {
        let permissions = FakePermissions()
        permissions.set(accessibility: .granted)
        let (coordinator, box, settings, _, scheduler) = makeCoordinator(permissions: permissions)
        coordinator.launch()
        settings.confirmActAfterExplanation()           // more permissive: waits for the debounce
        #expect(box.sessions.count == 1)
        scheduler.advance(by: SessionCoordinator.rebuildDelay)
        #expect(box.sessions.count == 2)
        #expect(box.sessions[1].configuration.mode == .act)

        _ = settings.requestMode(.dryRun)               // less permissive: immediate
        try #require(box.sessions.count == 3)
        #expect(box.sessions[1].settingsStops == 1)
        #expect(box.sessions[1].cancels == 0)            // Kit keeps the first reason: never the generic one first
        #expect(box.sessions[2].configuration.mode == .dryRun)
        #expect(coordinator.configuration?.mode == .dryRun)

        settings.setMaxSeconds(60)
        try #require(box.sessions.count == 4)
        #expect(box.sessions[3].configuration.limits.maxSeconds == 60)
        settings.addExcluded("com.example.bank")
        try #require(box.sessions.count == 5)
        #expect(box.sessions[4].configuration.excludedBundleIDs.contains("com.example.bank"))

        settings.setMaxSeconds(240)                         // more permissive again: debounced
        #expect(box.sessions.count == 5)
        scheduler.advance(by: SessionCoordinator.rebuildDelay)
        #expect(box.sessions.count == 6)
        #expect(await eventually { scheduler.pendingCount == 0 })   // no rebuild left, no old session still ending
    }

    @Test("A restrictive change also cancels a pending debounced rebuild (no stale, more permissive rebuild later)")
    func restrictiveCancelsPending() throws {
        let (coordinator, box, settings, _, scheduler) = makeCoordinator()
        coordinator.launch()
        settings.setMaxSeconds(480)
        settings.setMaxSeconds(60)
        try #require(box.sessions.count == 2)
        #expect(box.sessions[1].configuration.limits.maxSeconds == 60)
        scheduler.advance(by: 1)
        #expect(box.sessions.count == 2)
    }

    @Test("Rebuild while an approval is pending: panel dismissed, request denied, nothing left pending")
    func rebuildDuringApproval() async {
        let scheduler = ManualScheduler()
        let presenter = FakePresenter()
        let approval = ApprovalModel(scheduler: scheduler, uptime: { scheduler.uptime })
        approval.presenter = presenter
        let (coordinator, box, _, _, _) = makeCoordinator(scheduler: scheduler, approval: approval)
        coordinator.launch()
        var answer: Bool?
        box.sessions[0].turn = { answer = await approval.request(Sample.request) }
        coordinator.submit(typed: "premi Invia")
        #expect(await eventually { approval.prompt != nil })
        #expect(presenter.log == ["present"])

        coordinator.rebuild()
        #expect(presenter.log == ["present", "dismiss"])
        #expect(approval.prompt == nil)
        #expect(!approval.isPending)
        #expect(await eventually { answer == false })
        #expect(box.sessions.count == 2)
        #expect(box.sessions[0].settingsStops == 1)
    }

    @Test("Without Accessibility: a session exists for typed commands but is never started")
    func noAccessibilityNoStart() async {
        let (coordinator, box, _, _, _) = makeCoordinator()
        coordinator.launch()
        #expect(box.sessions.count == 1)
        #expect(box.sessions[0].starts.isEmpty)
        #expect(!coordinator.isListening)
        coordinator.submit(typed: "  scorri giù ")
        #expect(await eventually { box.sessions[0].handled == ["scorri giù"] })
    }

    @Test("Accessibility granted later → started once, without preparing the voice")
    func startsWhenAccessibilityArrives() {
        let permissions = FakePermissions()
        let (coordinator, box, _, _, _) = makeCoordinator(permissions: permissions)
        coordinator.launch()
        coordinator.permissionsMayHaveChanged()
        #expect(box.sessions[0].starts.isEmpty)
        permissions.set(accessibility: .granted)
        coordinator.permissionsMayHaveChanged()
        coordinator.permissionsMayHaveChanged()
        #expect(box.sessions[0].starts == [false])
        #expect(coordinator.isListening)
    }

    @Test("With Accessibility at launch: started at once; preparingVoice is false until the voice is ready")
    func startsAtLaunchWithAccessibility() async {
        let permissions = FakePermissions()
        permissions.set(accessibility: .granted)
        let engine = FakeVoiceEngine()
        let (coordinator, box, _, voice, _) = makeCoordinator(permissions: permissions, engine: engine)
        coordinator.launch()
        #expect(box.sessions[0].starts == [false])
        #expect(engine.prepareCalls == 0)

        voice.prepareExplicitly()
        #expect(await eventually { box.sessions[0].starts == [false, true] })
        #expect(engine.prepareCalls == 1)
    }

    @Test("With the stored voice flag the session gets preparingVoice: true only after the app's prepare succeeded")
    func storedFlag() async {
        let permissions = FakePermissions()
        permissions.set(accessibility: .granted)
        let store = freshStore()
        store.set(true, forKey: PreferenceKey.voicePrepared)
        let engine = FakeVoiceEngine()
        let (coordinator, box, _, _, _) = makeCoordinator(permissions: permissions, engine: engine, store: store)
        coordinator.launch()
        #expect(box.sessions[0].starts.first == false)
        #expect(await eventually { box.sessions[0].starts.last == true })
        #expect(engine.prepareCalls == 1)
    }

    @Test("A start failure is reported and the app keeps going (typed commands still work)")
    func startFailure() async {
        let permissions = FakePermissions()
        permissions.set(accessibility: .granted)
        let box = Box()
        let store = freshStore()
        let coordinator = SessionCoordinator(
            settings: SettingsModel(store: store),
            voice: VoicePreparationModel(engine: FakeVoiceEngine(), store: store, isModelCached: { false }),
            permissions: permissions, scheduler: ManualScheduler()
        ) { configuration in
            let session = FakeSession(configuration: configuration)
            session.startError = FakeStartError()
            box.sessions.append(session)
            return session
        }
        coordinator.launch()
        #expect(!coordinator.isListening)
        #expect(coordinator.startError?.contains("tastiera") == true)
        coordinator.submit(typed: "apri Safari")
        #expect(await eventually { box.sessions[0].handled == ["apri Safari"] })
    }

    @Test("A permissive settings change rebuilds (debounced): old session shut down, new one built with the new configuration")
    func rebuildOnSettingsChange() {
        let permissions = FakePermissions()
        permissions.set(accessibility: .granted)
        let (coordinator, box, settings, _, scheduler) = makeCoordinator(permissions: permissions)
        coordinator.launch()
        settings.setSpokenReplies(true)
        settings.setMaxSeconds(480)   // a raise: not less permissive, so debounced
        #expect(box.sessions.count == 1)
        scheduler.advance(by: SessionCoordinator.rebuildDelay)
        #expect(box.sessions.count == 2)
        #expect(box.sessions[0].settingsStops == 1)
        #expect(box.sessions[1].configuration.spokenReplies == true)
        #expect(box.sessions[1].configuration.limits.maxSeconds == 480)
        #expect(box.sessions[1].starts == [false])
    }

    @Test("An explicit rebuild (key saved or removed) is immediate")
    func explicitRebuild() {
        let (coordinator, box, _, _, _) = makeCoordinator()
        var statusChanges = 0
        coordinator.onStatusChange = { statusChanges += 1 }
        coordinator.launch()
        #expect(coordinator.buildCount == 1)
        coordinator.rebuild()
        #expect(coordinator.buildCount == 2)
        #expect(statusChanges >= 2)
        #expect(box.sessions.count == 2)
        #expect(box.sessions[0].settingsStops == 1)
        #expect(box.sessions[1].starts.isEmpty)   // still no Accessibility
    }

    @Test("Events of the current session reach the host; a replaced session's do not")
    func eventPump() async {
        let (coordinator, box, _, _, _) = makeCoordinator()
        var received: [SessionEvent] = []
        coordinator.onEvent = { received.append($0) }
        coordinator.launch()
        box.sessions[0].emit(.state(.thinking))
        #expect(await eventually { received == [.state(.thinking)] })
        coordinator.rebuild()
        box.sessions[0].emit(.state(.acting))
        box.sessions[1].emit(.heard("ciao"))
        #expect(await eventually { received.last == .heard("ciao") })
        #expect(!received.contains(.state(.acting)))
    }

    @Test("Typed text: blank input is ignored")
    func blankTyped() async {
        let (coordinator, box, _, _, _) = makeCoordinator()
        coordinator.launch()
        coordinator.submit(typed: "   ")
        try? await Task.sleep(for: .milliseconds(20))
        #expect(box.sessions[0].handled.isEmpty)
    }

    @Test("Shutdown stops the session")
    func shutdown() {
        let (coordinator, box, _, _, _) = makeCoordinator()
        coordinator.launch()
        coordinator.shutdown()
        #expect(box.sessions[0].shutdowns == 1)
        #expect(coordinator.session == nil)
    }
}
