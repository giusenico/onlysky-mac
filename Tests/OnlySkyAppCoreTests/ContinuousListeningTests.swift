// Continuous listening (no wake word): the owner flips a switch and OnlySky stays listening until it is
// switched off. The first activation shows an explanation that must be accepted once; the small listening
// model is downloaded only from that sheet's button, asked again whenever it is missing. Off at every launch
// unless the owner chose to resume it (and accepted the sheet, and the model is on disk); re-applied to a
// rebuilt session; a failure is shown and never retried by itself.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

struct FakeListeningError: Error, LocalizedError {
    var errorDescription: String? { "microfono occupato" }
}

/// The ~2 MB listening model: on disk or not; `prepare` can be held open to see the download in progress.
@MainActor
final class FakeListeningModel: ListeningModelPreparing {
    var isModelOnDisk: Bool
    let downloadDescription = "Modello di ascolto: circa 2 MB, scaricato una volta sola."
    var failure: Error?
    var holdDownload = false
    private(set) var prepareCalls = 0
    private var pending: CheckedContinuation<Void, Never>?

    init(onDisk: Bool) {
        isModelOnDisk = onDisk
    }

    func prepare() async throws {
        prepareCalls += 1
        if holdDownload {
            await withCheckedContinuation { pending = $0 }
        }
        if let failure { throw failure }
        isModelOnDisk = true
    }

    func finishDownload() {
        pending?.resume()
        pending = nil
    }
}

@MainActor
private final class Harness {
    let store = InMemoryPreferences()
    let model: FakeListeningModel
    var session: FakeSession? = FakeSession(configuration: Harness.configuration)
    let scheduler = ManualScheduler()
    lazy var listening = ContinuousListeningModel(
        store: store, preparer: model, scheduler: scheduler, session: { [unowned self] in self.session }
    )

    static let configuration = SessionConfiguration(
        mode: .dryRun, limits: RunLimits(), excludedBundleIDs: [], sensitiveBundleIDs: [], spokenReplies: true, talkKeyCode: 61
    )

    /// `explained`: the current explanation accepted; `explainedBefore`: only the previous one.
    init(onDisk: Bool = true, explained: Bool = false, explainedBefore: Bool = false, relaunch: Bool = false) {
        model = FakeListeningModel(onDisk: onDisk)
        if explained { store.set(true, forKey: PreferenceKey.continuousListeningExplainedNow) }
        if explainedBefore { store.set(true, forKey: PreferenceKey.continuousListeningExplained) }
        if relaunch { store.set(true, forKey: PreferenceKey.continuousListeningRelaunch) }
    }
}

@Suite("Continuous listening: the activation sheet")
@MainActor
struct ContinuousListeningSheetTests {
    @Test("First time, model on disk: the sheet asks; «Attiva» stores the acceptance and switches on")
    func firstTimeOnDisk() async throws {
        let h = Harness()
        h.listening.requestOn()
        let sheet = try #require(h.listening.sheet)
        #expect(!sheet.needsDownload)
        #expect(sheet.confirmTitle == "Attiva")
        #expect(sheet.downloadDescription == nil)
        #expect(h.session?.continuousCalls == [])
        h.listening.confirmSheet()
        #expect(h.listening.sheet == nil)
        #expect(h.store.object(forKey: PreferenceKey.continuousListeningExplainedNow) as? Bool == true)
        #expect(h.listening.status == .starting)
        #expect(h.listening.isChecked)
        try #require(await eventually { h.listening.status == .on })
        #expect(h.session?.continuousCalls == [true])
        #expect(h.model.prepareCalls == 0)
    }

    @Test("«Annulla»: nothing stored, nothing switched on")
    func cancel() {
        let h = Harness()
        h.listening.requestOn()
        h.listening.cancelSheet()
        #expect(h.listening.sheet == nil)
        #expect(h.listening.status == .off)
        #expect(h.store.object(forKey: PreferenceKey.continuousListeningExplainedNow) == nil)
        #expect(h.store.object(forKey: PreferenceKey.continuousListeningExplained) == nil)
        #expect(h.session?.continuousCalls == [])
    }

    @Test("Accepted once and model on disk: no sheet, straight on")
    func accepted() async throws {
        let h = Harness(explained: true)
        h.listening.requestOn()
        #expect(h.listening.sheet == nil)
        try #require(await eventually { h.listening.status == .on })
        #expect(h.session?.continuousCalls == [true])
    }

    @Test("Model missing: the sheet shows the download and «Scarica e attiva»; nothing downloads before the click")
    func missingModel() async throws {
        for explained in [false, true] {
            let h = Harness(onDisk: false, explained: explained)
            h.listening.requestOn()
            let sheet = try #require(h.listening.sheet)
            #expect(sheet.needsDownload)
            #expect(sheet.confirmTitle == "Scarica e attiva")
            #expect(sheet.downloadDescription == h.model.downloadDescription)
            #expect(sheet.phase == .asking)
            #expect(h.model.prepareCalls == 0)
            h.listening.cancelSheet()
            #expect(h.model.prepareCalls == 0)
        }
    }

    @Test("Download in progress, then success: switches on")
    func downloadOK() async throws {
        let h = Harness(onDisk: false)
        h.model.holdDownload = true
        h.listening.requestOn()
        h.listening.confirmSheet()
        try #require(await eventually { h.model.prepareCalls == 1 })
        #expect(h.listening.sheet?.phase == .downloading)
        #expect(h.listening.sheet?.confirmTitle == "Scarica e attiva")
        h.listening.confirmSheet()                            // a second click while downloading: ignored
        h.model.finishDownload()
        try #require(await eventually { h.listening.status == .on })
        #expect(h.listening.sheet == nil)
        #expect(h.model.prepareCalls == 1)
        #expect(h.session?.continuousCalls == [true])
    }

    @Test("Download failed: the reason and «Riprova»; nothing switches on, no retry by itself; Riprova downloads again")
    func downloadFailed() async throws {
        let h = Harness(onDisk: false)
        h.model.failure = FakeListeningError()
        h.listening.requestOn()
        h.listening.confirmSheet()
        try #require(await eventually { h.listening.sheet?.phase == .failed("microfono occupato") })
        #expect(h.listening.sheet?.confirmTitle == "Riprova")
        #expect(h.listening.status == .off)
        #expect(h.session?.continuousCalls == [])
        try await Task.sleep(for: .milliseconds(20))
        #expect(h.model.prepareCalls == 1)
        h.model.failure = nil
        h.listening.confirmSheet()
        try #require(await eventually { h.listening.status == .on })
        #expect(h.model.prepareCalls == 2)
    }

    @Test("Cancelled while downloading: a late success does not switch on")
    func cancelWhileDownloading() async throws {
        let h = Harness(onDisk: false)
        h.model.holdDownload = true
        h.listening.requestOn()
        h.listening.confirmSheet()
        try #require(await eventually { h.model.prepareCalls == 1 })
        h.listening.cancelSheet()
        h.model.finishDownload()
        try await Task.sleep(for: .milliseconds(20))
        #expect(h.listening.status == .off)
        #expect(h.session?.continuousCalls == [])
    }

    @Test("Model deleted later: asked again before any download, even though accepted")
    func askAgainWhenMissing() async throws {
        let h = Harness(explained: true)
        h.model.isModelOnDisk = false
        h.listening.requestOn()
        #expect(h.listening.sheet?.needsDownload == true)
        #expect(h.model.prepareCalls == 0)
    }

    @Test("The sheet's texts: microphone, chat or actions, what goes to Claude and what stays, mistakes, the click, how to turn it off")
    func texts() {
        let lines = ContinuousListeningModel.explanation(talkKey: "⌥ Opzione destro")
        #expect(ContinuousListeningModel.sheetTitle == "Attivare l'ascolto continuo?")
        #expect(lines == [
            "Il microfono resta aperto: il pallino arancione di macOS resta acceso.",
            "Puoi chiedere un'azione o fare due chiacchiere, e cambiare idea mentre lavora: «lascia stare, apri Spotify».",
            "L'audio non lascia il Mac: la voce viene trascritta qui.",
            "Quando parli con OnlySky, il testo della frase va a Claude se serve per risponderti o agire.",
            "Se una frase potrebbe essere per OnlySky, il testo va a Claude per capirlo, con gli ultimi scambi: al massimo 20 al minuto. Tutte le altre restano sul Mac.",
            "OnlySky può sbagliarsi: anche video, chiamate e altre persone possono sembrare una richiesta.",
            "Le azioni rischiose aspettano sempre il tuo clic: la voce non approva mai.",
            "Per spegnerlo: il menu di OnlySky, un tocco su ⌥ Opzione destro, «smetti di ascoltare» o Esc due volte.",
        ])
        #expect(ContinuousListeningModel.cancelTitle == "Annulla")
        #expect(ContinuousListeningModel.downloadingText == "Scarico il modello di ascolto…")
        #expect(ContinuousListeningModel.downloadFailedPrefix == "Download non riuscito: ")
    }
}

@Suite("Continuous listening: on, off, failures, rebuilds")
@MainActor
struct ContinuousListeningSwitchTests {
    private func on(_ h: Harness) async throws {
        h.listening.requestOn()
        try #require(await eventually { h.listening.status == .on })
    }

    @Test("Off from the menu is immediate; the session is told")
    func offImmediate() async throws {
        let h = Harness(explained: true)
        try await on(h)
        h.listening.toggle()
        #expect(h.listening.status == .off)
        #expect(!h.listening.isChecked)
        try #require(await eventually { h.session?.continuousCalls == [true, false] })
    }

    @Test("toggle: off → on (through the sheet rules), on → off")
    func toggle() async throws {
        let h = Harness(explained: true)
        h.listening.toggle()
        try #require(await eventually { h.listening.status == .on })
        h.listening.toggle()
        #expect(h.listening.status == .off)
    }

    @Test("The session refuses: the reason is shown, unchecked, no retry, not re-applied on rebuild")
    func refused() async throws {
        let h = Harness(explained: true)
        h.session?.continuousError = FakeListeningError()
        h.listening.requestOn()
        try #require(await eventually { h.listening.status == .failed("microfono occupato") })
        #expect(!h.listening.isChecked)
        h.session = FakeSession(configuration: Harness.configuration)
        h.listening.sessionBuilt()
        h.listening.voiceChanged(.ready)
        try await Task.sleep(for: .milliseconds(20))
        #expect(h.session?.continuousCalls == [])
        #expect(h.listening.status == .failed("microfono occupato"))
    }

    @Test("Kit reports failed: shown, unchecked, never retried by itself")
    func kitFailed() async throws {
        let h = Harness(explained: true)
        try await on(h)
        h.listening.apply(.failed("modello di ascolto mancante"))
        #expect(h.listening.status == .failed("modello di ascolto mancante"))
        #expect(!h.listening.isChecked)
        h.session = FakeSession(configuration: Harness.configuration)
        h.listening.sessionBuilt()
        h.listening.voiceChanged(.ready)
        try await Task.sleep(for: .milliseconds(20))
        #expect(h.session?.continuousCalls == [])
        #expect(h.listening.status == .failed("modello di ascolto mancante"))
    }

    @Test("Kit turned it off by itself («smetti di ascoltare», double Esc): unchecked and not re-applied")
    func kitOff() async throws {
        let h = Harness(explained: true)
        try await on(h)
        h.listening.apply(.off)
        #expect(h.listening.status == .off)
        h.session = FakeSession(configuration: Harness.configuration)
        h.listening.sessionBuilt()
        h.listening.voiceChanged(.ready)
        try await Task.sleep(for: .milliseconds(20))
        #expect(h.session?.continuousCalls == [])
        #expect(h.listening.status == .off)
    }

    @Test("Kit's «starting» or «on» from before the owner switched it off changes nothing")
    func kitReportsWhileOff() async throws {
        let h = Harness(explained: true)
        h.listening.apply(.on)
        #expect(h.listening.status == .off)
        try await on(h)
        h.listening.turnOff()
        h.listening.apply(.starting)
        #expect(h.listening.status == .off)
    }

    @Test("Kit opened the microphone by itself, for a dictation: it shows on, and the switch turns it off")
    func openedByKit() async throws {
        let h = Harness(explained: true)
        h.listening.apply(.starting)
        #expect(h.listening.status == .starting)
        h.listening.apply(.on)
        #expect(h.listening.status == .on && h.listening.isChecked)
        h.listening.toggle()
        #expect(h.listening.status == .off && h.listening.sheet == nil)
        #expect(await eventually { h.session?.continuousCalls == [false] })
    }

    @Test("What Kit opened by itself is not the owner's choice: a rebuilt session is not asked for it")
    func openedByKitAndRebuilt() async throws {
        let h = Harness(explained: true)
        h.listening.apply(.starting)
        h.listening.apply(.on)
        h.session = FakeSession(configuration: Harness.configuration)
        h.listening.sessionBuilt()
        #expect(h.listening.status == .off)
        h.listening.voiceChanged(.ready)
        try await Task.sleep(for: .milliseconds(20))
        #expect(h.session?.continuousCalls == [])
        h.listening.apply(.starting)
        #expect(h.listening.status == .starting)
    }

    @Test("A status change that is not a rebuild (same build count) leaves a running switch alone")
    func sameBuildIgnored() async throws {
        let h = Harness(explained: true)
        h.listening.sessionBuiltIfNew(buildCount: 1)
        try await on(h)
        h.listening.sessionBuiltIfNew(buildCount: 1)
        #expect(h.listening.status == .on)
        h.listening.sessionBuiltIfNew(buildCount: 2)
        #expect(h.listening.status == .starting)
    }

    @Test("A stale «off» while starting (a fresh session's first word) does not undo the switch")
    func staleOffWhileStarting() async throws {
        let h = Harness(explained: true)
        h.session?.holdContinuous = true
        h.listening.requestOn()
        #expect(h.listening.status == .starting)
        h.listening.apply(.off)
        #expect(h.listening.status == .starting)
        h.session?.finishContinuous()
        try #require(await eventually { h.listening.status == .on })
    }

    /// Lets what is already on its way run: enough turns of the main actor for a call to come back.
    private func settle() async {
        for _ in 0..<20 { await Task.yield() }
    }

    /// The owner's choice is off: a new session, with its voice ready, is given nothing.
    private func staysOffAfterRebuild(_ h: Harness) async {
        let fresh = FakeSession(configuration: Harness.configuration)
        h.session = fresh
        h.listening.sessionBuilt()
        h.listening.voiceChanged(.ready)
        await settle()
        #expect(fresh.continuousCalls == [])
        #expect(h.listening.status == .off)
    }

    @Test("Double Esc while Kit takes the microphone back («starting» after «on»): off, and never on again by itself")
    func offWhileItComesBack() async throws {
        let h = Harness(explained: true)
        try await on(h)
        h.listening.apply(.starting)
        h.listening.apply(.off)
        #expect(h.listening.status == .off)
        #expect(!h.listening.isChecked)
        await staysOffAfterRebuild(h)
    }

    @Test("Double Esc once Kit has begun the switch-on: off, though the start itself then ends well")
    func offOnceKitBegan() async throws {
        let h = Harness(explained: true)
        h.session?.holdContinuous = true
        h.listening.requestOn()
        h.listening.apply(.starting)
        h.listening.apply(.off)
        #expect(h.listening.status == .off)
        let session = h.session
        #expect(await eventually { session?.isHoldingContinuous == true })
        session?.finishContinuous()
        #expect(await eventually { session?.continuousCalls == [true] })
        await settle()
        #expect(h.listening.status == .off)
        await staysOffAfterRebuild(h)
    }

    @Test("Double Esc while a new session's voice is awaited: nothing switches on when it is ready")
    func offWhileTheVoiceIsAwaited() async throws {
        let h = Harness(explained: true)
        try await on(h)
        let fresh = FakeSession(configuration: Harness.configuration)
        h.session = fresh
        h.listening.sessionBuilt()
        h.listening.killSwitch()
        #expect(h.listening.status == .off)
        #expect(h.scheduler.pendingCount == 0)
        h.listening.voiceChanged(.ready)
        await settle()
        #expect(!fresh.continuousCalls.contains(true))
    }

    @Test("Double Esc between the request and Kit's «starting»: off, and the session is told")
    func killSwitchBeforeKitBegins() async throws {
        let h = Harness(explained: true)
        h.listening.requestOn()
        h.listening.killSwitch()
        #expect(h.listening.status == .off)
        #expect(await eventually { h.session?.continuousCalls == [true, false] })
        #expect(h.listening.status == .off)
        await staysOffAfterRebuild(h)
    }

    @Test("Turned off while the switch-on was in flight: stays off")
    func offDuringStart() async throws {
        let h = Harness(explained: true)
        h.session?.holdContinuous = true
        h.listening.requestOn()
        h.listening.turnOff()
        h.session?.finishContinuous()
        try await Task.sleep(for: .milliseconds(20))
        #expect(h.listening.status == .off)
        h.listening.apply(.on)                                // Kit's late report: we asked for off already
        #expect(h.listening.status == .off)
    }

    @Test("Rebuilt session while on: re-applied to the new session once its voice is ready")
    func reapplied() async throws {
        let h = Harness(explained: true)
        try await on(h)
        let fresh = FakeSession(configuration: Harness.configuration)
        h.session = fresh
        h.listening.sessionBuilt()
        #expect(h.listening.status == .starting)
        #expect(h.listening.isChecked)
        h.listening.voiceChanged(.preparing)
        try await Task.sleep(for: .milliseconds(20))
        #expect(fresh.continuousCalls == [])
        h.listening.voiceChanged(.ready)
        try #require(await eventually { fresh.continuousCalls == [true] && h.listening.status == .on })
        // Later voice reports (another «ready» after a restart) do not switch on twice.
        h.listening.voiceChanged(.ready)
        try await Task.sleep(for: .milliseconds(20))
        #expect(fresh.continuousCalls == [true])
    }

    @Test("Waiting for the voice: the voice unavailable stops the wait at once, unchecked, with its reason; no retry")
    func voiceUnavailable() async throws {
        let h = Harness(explained: true)
        try await on(h)
        let fresh = FakeSession(configuration: Harness.configuration)
        h.session = fresh
        h.listening.sessionBuilt()
        h.listening.voiceChanged(.unavailable("modello vocale assente"))
        #expect(h.listening.status == .failed("Ascolto continuo non avviato: modello vocale assente"))
        #expect(!h.listening.isChecked)
        #expect(h.scheduler.pendingCount == 0)
        // Nothing switches on later by itself: not a later «ready», not a rebuild.
        h.listening.voiceChanged(.ready)
        h.listening.sessionBuilt()
        h.listening.voiceChanged(.ready)
        try await Task.sleep(for: .milliseconds(20))
        #expect(fresh.continuousCalls == [])
        #expect(h.listening.status == .failed("Ascolto continuo non avviato: modello vocale assente"))
    }

    @Test("The voice not ready within 60 s: said, unchecked, and on all the same once it is")
    func voiceTimeout() async throws {
        #expect(ContinuousListeningModel.voiceWaitLimit == 60)
        #expect(ContinuousListeningModel.voiceNotReadyText == "Ascolto continuo: la voce non è ancora pronta, parte appena lo è")
        let h = Harness(onDisk: true, explained: true, relaunch: true)
        h.listening.launch()
        #expect(h.listening.status == .starting)
        h.listening.voiceChanged(.preparing)
        h.scheduler.advance(by: ContinuousListeningModel.voiceWaitLimit - 0.001)
        #expect(h.listening.status == .starting)
        h.scheduler.advance(by: 0.001)
        #expect(h.listening.status == .failed(ContinuousListeningModel.voiceNotReadyText))
        #expect(!h.listening.isChecked)
        h.listening.voiceChanged(.preparing)
        h.listening.apply(.off)
        #expect(h.session?.continuousCalls == [])
        h.listening.voiceChanged(.ready)
        try #require(await eventually { h.listening.status == .on })
        #expect(h.session?.continuousCalls == [true])
    }

    @Test("The voice late, and listening not wanted any more: nothing goes on by itself", arguments: ["off", "escape", "unavailable"])
    func lateAndUnwanted(how: String) async {
        let h = Harness(onDisk: true, explained: true, relaunch: true)
        h.listening.launch()
        h.scheduler.advance(by: ContinuousListeningModel.voiceWaitLimit)
        switch how {
        case "off":
            // The switch looks off: a click asks for it again, the next one switches it off.
            h.listening.toggle()
            #expect(h.listening.status == .starting && h.session?.continuousCalls == [])
            h.listening.toggle()
        case "escape": h.listening.killSwitch()
        default: h.listening.voiceChanged(.unavailable("modello vocale assente"))
        }
        h.listening.voiceChanged(.ready)
        h.scheduler.advance(by: ContinuousListeningModel.voiceWaitLimit)
        await settle()
        #expect(h.session?.continuousCalls.contains(true) == false && !h.listening.isChecked)
    }

    @Test("The normal path: the voice ready in time cancels the time limit")
    func voiceInTime() async throws {
        let h = Harness(explained: true)
        try await on(h)
        h.session = FakeSession(configuration: Harness.configuration)
        h.listening.sessionBuilt()
        #expect(h.scheduler.pendingCount == 1)
        h.scheduler.advance(by: 30)
        h.listening.voiceChanged(.ready)
        #expect(h.scheduler.pendingCount == 0)
        try #require(await eventually { h.session?.continuousCalls == [true] && h.listening.status == .on })
        h.scheduler.advance(by: ContinuousListeningModel.voiceWaitLimit)
        #expect(h.listening.status == .on)
    }

    @Test("Switched off while waiting: the time limit is dropped too")
    func offCancelsTimeLimit() {
        let h = Harness(onDisk: true, explained: true, relaunch: true)
        h.listening.launch()
        h.listening.turnOff()
        #expect(h.scheduler.pendingCount == 0)
        h.scheduler.advance(by: ContinuousListeningModel.voiceWaitLimit)
        #expect(h.listening.status == .off)
    }

    @Test("Turned off while waiting for the voice: the voice arriving later switches nothing on")
    func offWhileWaitingForVoice() async throws {
        let h = Harness(explained: true)
        try await on(h)
        let fresh = FakeSession(configuration: Harness.configuration)
        h.session = fresh
        h.listening.sessionBuilt()
        h.listening.toggle()
        #expect(h.listening.status == .off)
        h.listening.voiceChanged(.ready)
        try await Task.sleep(for: .milliseconds(20))
        #expect(fresh.continuousCalls == [false])
        #expect(h.listening.status == .off)
    }

    @Test("A manual switch-on does not wait for a voice report (the session explains if the voice is not ready)")
    func manualIsImmediate() async throws {
        let h = Harness(explained: true)
        h.listening.requestOn()
        try #require(await eventually { h.session?.continuousCalls == [true] })
    }

    @Test("Rebuilt while off: nothing sent")
    func notReappliedWhenOff() async throws {
        let h = Harness(explained: true)
        h.listening.sessionBuilt()
        try await Task.sleep(for: .milliseconds(20))
        #expect(h.session?.continuousCalls == [])
    }

    @Test("No session yet: a visible failure, not a silent no-op")
    func noSession() {
        let h = Harness(explained: true)
        h.session = nil
        h.listening.requestOn()
        #expect(h.listening.status == .failed(ContinuousListeningModel.noSessionText))
    }

    @Test("No microphone there: still wanted, on when Kit says so, and given again to a rebuilt session")
    func waitingForTheMicrophone() async throws {
        let h = Harness(explained: true)
        h.session?.continuousError = ContinuousListeningWaiting()
        h.listening.requestOn()
        h.listening.apply(.starting)
        await settle()
        #expect(h.listening.status == .starting)
        #expect(h.listening.isChecked)
        let fresh = FakeSession(configuration: Harness.configuration)
        h.session = fresh
        h.listening.sessionBuilt()
        h.listening.voiceChanged(.ready)
        #expect(await eventually { fresh.continuousCalls == [true] })
        h.listening.apply(.on)
        #expect(h.listening.status == .on)
    }

    @Test("Kit's own «starting» and «on» are reflected while wanted")
    func kitReports() async throws {
        let h = Harness(explained: true)
        try await on(h)
        h.listening.apply(.starting)
        #expect(h.listening.status == .starting)
        h.listening.apply(.on)
        #expect(h.listening.status == .on)
    }
}

@Suite("Continuous listening at launch")
@MainActor
struct ContinuousListeningLaunchTests {
    @Test("Only with the setting on AND the sheet accepted AND the model on disk (all 8 cases)")
    func matrix() {
        for relaunch in [false, true] {
            for explained in [false, true] {
                for onDisk in [false, true] {
                    let expected = relaunch && explained && onDisk
                    #expect(ContinuousListeningModel.shouldActivateAtLaunch(relaunch: relaunch, explained: explained, modelOnDisk: onDisk) == expected)
                }
            }
        }
    }

    @Test("launch() switches on only in that case, with no sheet and no download")
    func launch() async throws {
        for relaunch in [false, true] {
            for explained in [false, true] {
                for onDisk in [false, true] {
                    let h = Harness(onDisk: onDisk, explained: explained, relaunch: relaunch)
                    h.listening.launch()
                    #expect(h.listening.sheet == nil)
                    #expect(h.model.prepareCalls == 0)
                    if relaunch && explained && onDisk {
                        // On its way; the session is asked once its voice (loaded at launch) is ready.
                        #expect(h.listening.status == .starting)
                        try await Task.sleep(for: .milliseconds(5))
                        #expect(h.session?.continuousCalls == [])
                        h.listening.voiceChanged(.ready)
                        try #require(await eventually { h.session?.continuousCalls == [true] && h.listening.status == .on })
                    } else {
                        h.listening.voiceChanged(.ready)
                        try await Task.sleep(for: .milliseconds(5))
                        #expect(h.session?.continuousCalls == [])
                        #expect(h.listening.status == .off)
                    }
                }
            }
        }
    }

    @Test("The setting is off by default, stored when changed; its texts")
    func setting() {
        let h = Harness()
        #expect(!h.listening.relaunchAtLaunch)
        h.listening.setRelaunchAtLaunch(true)
        #expect(h.store.object(forKey: PreferenceKey.continuousListeningRelaunch) as? Bool == true)
        #expect(ContinuousListeningModel.relaunchTitle == "Riattiva l'ascolto continuo all'avvio")
        #expect(ContinuousListeningModel.settingsSectionTitle == "Ascolto continuo")
        #expect(ContinuousListeningModel.settingsCaption.hasPrefix("All'avvio OnlySky torna subito in ascolto."))
        #expect(PreferenceKey.continuousListeningExplained == "continuousListeningExplained")
        #expect(PreferenceKey.continuousListeningExplainedNow == "continuousListeningExplained.v2")
        #expect(PreferenceKey.continuousListeningRelaunch == "continuousListening.relaunch")
    }

    @Test("Rebuilds go through the coordinator: a settings change re-applies the switch to the new session")
    func throughCoordinator() async throws {
        let harness = CoordinatorHarness()
        let model = FakeListeningModel(onDisk: true)
        let store = InMemoryPreferences()
        store.set(true, forKey: PreferenceKey.continuousListeningExplainedNow)
        let listening = ContinuousListeningModel(store: store, preparer: model, scheduler: harness.scheduler, session: { harness.coordinator.session })
        harness.coordinator.onStatusChange = { listening.sessionBuiltIfNew(buildCount: harness.coordinator.buildCount) }
        harness.coordinator.onEvent = { if case .voice(let voice) = $0 { listening.voiceChanged(voice) } }
        harness.coordinator.launch()
        listening.requestOn()
        try #require(await eventually { harness.sessions[0].continuousCalls == [true] })
        harness.settings.setMaxSeconds(480)
        harness.scheduler.advance(by: SessionCoordinator.rebuildDelay)
        try #require(harness.sessions.count == 2)
        #expect(listening.status == .starting)
        // The new session reports its voice through the coordinator's event pump.
        harness.sessions[1].emit(.voice(.ready))
        try #require(await eventually { harness.sessions[1].continuousCalls == [true] && listening.status == .on })
        #expect(harness.sessions[0].continuousCalls == [true])
    }
}

/// What leaves the Mac changed: an owner who accepted the previous explanation reads the new one once,
/// and their listening is not switched off for that.
@Suite("Continuous listening: the explanation that changed")
@MainActor
struct ContinuousListeningUpdateTests {
    private func resumed() async throws -> Harness {
        let h = Harness(explainedBefore: true, relaunch: true)
        h.listening.launch()
        h.listening.voiceChanged(.ready)
        try #require(await eventually { h.listening.status == .on })
        return h
    }

    @Test("At launch, listening resumes as before and the new explanation shows; «Ho capito» stores it, listening stays on")
    func acknowledged() async throws {
        let h = try await resumed()
        let sheet = try #require(h.listening.sheet)
        #expect(sheet.purpose == .update)
        #expect(sheet.title == "Ascolto continuo: cosa è cambiato")
        #expect(sheet.confirmTitle == "Ho capito")
        #expect(sheet.cancelTitle == "Spegni l'ascolto continuo")
        #expect(!sheet.needsDownload)
        h.listening.confirmSheet()
        #expect(h.listening.sheet == nil)
        #expect(h.listening.status == .on)
        #expect(h.session?.continuousCalls == [true])
        #expect(h.store.object(forKey: PreferenceKey.continuousListeningExplainedNow) as? Bool == true)
        // Not again.
        let next = ContinuousListeningModel(store: h.store, preparer: h.model, scheduler: h.scheduler, session: { nil })
        next.launch()
        #expect(next.status == .starting)
        #expect(next.sheet == nil)
    }

    @Test("«Spegni l'ascolto continuo»: off, nothing stored; switching it on again asks with the usual sheet")
    func declined() async throws {
        let h = try await resumed()
        h.listening.declineSheet()
        #expect(h.listening.sheet == nil)
        #expect(h.listening.status == .off)
        #expect(h.store.object(forKey: PreferenceKey.continuousListeningExplainedNow) == nil)
        try #require(await eventually { h.session?.continuousCalls == [true, false] })
        h.listening.requestOn()
        #expect(h.listening.sheet?.purpose == .activation)
        #expect(h.listening.status == .off)
    }

    @Test("The window closed without an answer: listening stays on, nothing stored (it shows again next time)")
    func closed() async throws {
        let h = try await resumed()
        h.listening.cancelSheet()
        #expect(h.listening.sheet == nil)
        #expect(h.listening.status == .on)
        #expect(h.store.object(forKey: PreferenceKey.continuousListeningExplainedNow) == nil)
    }

    @Test("Listening off, failed or switched off by Kit while it is up: it goes, there is nothing to acknowledge")
    func goesWithListening() async throws {
        let ends: [(ContinuousListeningModel) -> Void] = [{ $0.toggle() }, { $0.apply(.off) }, { $0.apply(.failed("x")) }]
        for end in ends {
            let h = try await resumed()
            #expect(h.listening.sheet != nil)
            end(h.listening)
            #expect(h.listening.sheet == nil)
            #expect(!h.listening.isChecked)
        }
    }

    @Test("Not resumed at launch: nothing shows by itself; switching it on shows the new explanation first")
    func notResumed() {
        let h = Harness(explainedBefore: true)
        h.listening.launch()
        #expect(h.listening.sheet == nil)
        #expect(h.listening.status == .off)
        h.listening.requestOn()
        #expect(h.listening.sheet?.purpose == .activation)
        #expect(h.listening.sheet?.confirmTitle == "Attiva")
        #expect(h.listening.sheet?.title == ContinuousListeningModel.sheetTitle)
        #expect(h.listening.sheet?.cancelTitle == "Annulla")
        #expect(h.listening.status == .off)
        h.listening.declineSheet()                            // here the second button is «Annulla»
        #expect(h.listening.sheet == nil)
        #expect(h.session?.continuousCalls == [])
    }
}
