// In the app: «Ascolta solo me» (one state, Kit's, remembered between launches), the recogniser's download, which
// only the owner's click starts, and forgetting the voice.
import Combine
import Foundation
import OnlySkyKit
import OnlySkyPlatform
import Testing
@testable import OnlySkyAppCore

private let learned = OwnerVoiceState(isModelOnDisk: true, isVoiceLearned: true)
private let on = OwnerVoiceState(isModelOnDisk: true, isVoiceLearned: true, onlyOwner: true)

@MainActor
private final class VoiceRig {
    let store: InMemoryPreferences
    let session: FakeOwnerVoice
    let model: OwnerVoiceModel

    init(_ state: OwnerVoiceState = OwnerVoiceState(), store: InMemoryPreferences = freshStore(), hasSession: Bool = true) {
        self.store = store
        let session = FakeOwnerVoice(state)
        self.session = session
        model = OwnerVoiceModel(store: store, downloadDescription: "Modello di prova: circa 29 MB da Hugging Face") { hasSession ? session : nil }
        model.refresh()
    }

    var remembered: Bool? { store.object(forKey: PreferenceKey.onlyOwner) as? Bool }
}

@Suite("Ascolta solo me: one state, remembered")
@MainActor
struct OnlyOwnerTests {
    @Test("Off at first; Kit's event is the state, and what is remembered, both ways")
    func event() {
        let rig = VoiceRig(learned)
        #expect(!rig.model.state.onlyOwner)
        #expect(rig.remembered == nil)
        rig.model.apply(on)
        #expect(rig.model.state == on)
        #expect(rig.remembered == true)
        rig.model.apply(learned)
        #expect(!rig.model.state.onlyOwner)
        #expect(rig.remembered == false)
    }

    @Test("By hand: Kit is asked, and what Kit then says is what shows")
    func byHand() {
        let rig = VoiceRig(learned)
        rig.model.setOnlyOwner(true)
        #expect(rig.session.log == ["on"])
        #expect(rig.model.state.onlyOwner)
        #expect(rig.remembered == true)
        rig.model.setOnlyOwner(false)
        #expect(rig.session.log == ["on", "off"])
        #expect(!rig.model.state.onlyOwner)
        #expect(rig.remembered == false)
    }

    @Test("It cannot be turned on without a learned voice and its recogniser; Kit refusing leaves it off", arguments: [
        OwnerVoiceState(), OwnerVoiceState(isModelOnDisk: true), OwnerVoiceState(isVoiceLearned: true),
    ])
    func notWithoutAVoice(state: OwnerVoiceState) {
        let rig = VoiceRig(state)
        #expect(!rig.model.canSwitchOnlyOwner)
        rig.session.refusesOnlyOwner = true
        rig.model.setOnlyOwner(true)
        #expect(!rig.model.state.onlyOwner)
        #expect(rig.remembered != true)
    }

    @Test("Turning it off works in every state: voice or recogniser gone, downloading, no session", arguments: [
        on, OwnerVoiceState(isModelOnDisk: false, isVoiceLearned: true, onlyOwner: true),
        OwnerVoiceState(isModelOnDisk: true, isVoiceLearned: false, onlyOwner: true), OwnerVoiceState(onlyOwner: true),
    ])
    func alwaysOff(state: OwnerVoiceState) {
        let rig = VoiceRig(state)
        rig.model.apply(state)
        #expect(rig.remembered == true)
        #expect(rig.model.canSwitchOnlyOwner)
        rig.model.startDownload()
        rig.model.setOnlyOwner(false)
        #expect(rig.session.count("off") == 1)
        #expect(!rig.model.state.onlyOwner)
        #expect(rig.remembered == false)

        let alone = VoiceRig(hasSession: false)
        alone.model.apply(state)
        #expect(alone.remembered == true)
        alone.model.setOnlyOwner(false)
        #expect(!alone.model.state.onlyOwner)
        #expect(alone.remembered == false)
    }

    @Test("Given back to a new session only when remembered; if Kit cannot, it is forgotten and asked no more")
    func restored() {
        let store = freshStore()
        let rig = VoiceRig(learned, store: store)
        rig.model.sessionBuilt(rig.session)
        #expect(rig.session.log.isEmpty)

        store.set(true, forKey: PreferenceKey.onlyOwner)
        rig.model.sessionBuilt(rig.session)
        #expect(rig.session.log == ["restore"])
        #expect(rig.model.state.onlyOwner)
        #expect(rig.remembered == true)

        let gone = VoiceRig(store: store)
        #expect(gone.remembered == true, "looking at a session not told yet is not the owner's choice")
        gone.session.refusesOnlyOwner = true
        gone.model.sessionBuilt(gone.session)
        #expect(gone.session.log == ["restore"])
        #expect(!gone.model.state.onlyOwner)
        #expect(gone.remembered == false)
        gone.model.sessionBuilt(gone.session)
        #expect(gone.session.log == ["restore"])
    }

    @Test("In the menu only with a voice learned; or on, so that it can always be turned off")
    func menu() {
        #expect(!OwnerVoiceTexts.showsInMenu(OwnerVoiceState()))
        #expect(!OwnerVoiceTexts.showsInMenu(OwnerVoiceState(isModelOnDisk: true)))
        #expect(OwnerVoiceTexts.showsInMenu(learned))
        #expect(OwnerVoiceTexts.showsInMenu(OwnerVoiceState(isVoiceLearned: true)))
        #expect(OwnerVoiceTexts.showsInMenu(OwnerVoiceState(onlyOwner: true)))
        #expect(OwnerVoiceTexts.onlyOwner == "Ascolta solo me")
    }
}

@Suite("Ascolta solo me: launches and rebuilt sessions")
@MainActor
struct OnlyOwnerSessionTests {
    private func harness(remembered: Bool) -> (CoordinatorHarness, OwnerVoiceModel, InMemoryPreferences) {
        let store = freshStore()
        store.set(remembered, forKey: PreferenceKey.onlyOwner)
        let permissions = FakePermissions()
        permissions.grantAll()
        let harness = CoordinatorHarness(permissions: permissions)
        let coordinator = harness.coordinator
        let model = OwnerVoiceModel(store: store, downloadDescription: "") { [weak coordinator] in coordinator?.session }
        coordinator.onSessionBuilt = { model.sessionBuilt($0) }
        coordinator.onSessionEnding = { model.sessionEnding($0) }
        coordinator.onEvent = { if case .voiceState(let state) = $0 { model.apply(state) } }
        return (harness, model, store)
    }

    @Test("Remembered: every session gets it back before it listens")
    func beforeListening() {
        let (harness, model, _) = harness(remembered: true)
        harness.coordinator.launch()
        #expect(harness.sessions[0].voice.log == ["restore", "start"])
        harness.coordinator.rebuild()
        #expect(harness.sessions.count == 2)
        #expect(harness.sessions[1].voice.log == ["restore", "start"])
        #expect(model.state.onlyOwner)
        harness.coordinator.shutdown()
    }

    @Test("Not remembered: no session is asked anything")
    func off() {
        let (harness, _, _) = harness(remembered: false)
        harness.coordinator.launch()
        #expect(harness.sessions[0].voice.log == ["start"])
        harness.coordinator.shutdown()
    }

    @Test("Said by voice just before a rebuild, its event still on the way: the new session gets the new choice")
    func notLost() {
        let (harness, model, store) = harness(remembered: true)
        harness.coordinator.launch()
        harness.sessions[0].voice.voiceState.onlyOwner = false      // «ascolta tutti»: the event has not arrived
        harness.coordinator.rebuild()
        #expect(harness.sessions[1].voice.log == ["start"])
        #expect(!model.state.onlyOwner)
        #expect(store.object(forKey: PreferenceKey.onlyOwner) as? Bool == false)
        harness.coordinator.shutdown()
    }

    @Test("A replaced session's last word about it is not the new one's")
    func retired() async {
        let (harness, model, store) = harness(remembered: true)
        harness.coordinator.launch()
        harness.sessions[0].farewell = [.voiceState(OwnerVoiceState()), .state(.idle)]
        var idle = 0
        let apply = harness.coordinator.onEvent
        harness.coordinator.onEvent = { apply?($0); if case .state(.idle) = $0 { idle += 1 } }
        harness.coordinator.rebuild()
        #expect(await eventually { idle == 1 })
        #expect(model.state.onlyOwner)
        #expect(store.object(forKey: PreferenceKey.onlyOwner) as? Bool == true)
        harness.coordinator.shutdown()
    }
}

@Suite("The voice recogniser: downloaded only from the owner's click")
@MainActor
struct VoiceModelDownloadTests {
    @Test("Nothing else starts it: launch, a remembered choice, an event, the menu, learning, forgetting")
    func onlyTheClick() async {
        let store = freshStore()
        store.set(true, forKey: PreferenceKey.onlyOwner)
        let rig = VoiceRig(store: store)
        rig.session.refusesOnlyOwner = true
        rig.model.sessionBuilt(rig.session)
        rig.model.apply(OwnerVoiceState())
        rig.model.refresh()
        rig.model.setOnlyOwner(true)
        rig.model.forget()
        let learning = VoiceEnrolmentModel { rig.session }
        learning.begin()
        #expect(await eventually { rig.session.count("begin") == 1 })
        learning.end()
        #expect(await eventually { rig.session.count("end") == 1 })
        #expect(rig.session.count("download") == 0)
        #expect(rig.model.download == .idle)
    }

    @Test("One at a time; the progress only grows; at the end Kit's state shows")
    func progress() async {
        let rig = VoiceRig()
        rig.model.startDownload()
        rig.model.startDownload()
        #expect(rig.model.download == .running(percent: 0))
        #expect(await eventually { rig.session.progress != nil })
        #expect(rig.session.count("download") == 1)
        rig.session.progress?(0.42)
        #expect(await eventually { rig.model.download == .running(percent: 42) })
        rig.session.progress?(0.1)
        rig.session.progress?(.nan)
        rig.session.progress?(7)
        #expect(await eventually { rig.model.download == .running(percent: 100) })
        rig.session.finishDownload()
        #expect(await eventually { rig.model.download == .idle })
        #expect(rig.model.state.isModelOnDisk)
        rig.model.startDownload()
        #expect(rig.model.download == .idle, "there already")
    }

    @Test("«Annulla» stops it at once, a late word of it changes nothing, and it can start again")
    func cancel() async {
        let rig = VoiceRig()
        rig.model.startDownload()
        #expect(await eventually { rig.session.progress != nil })
        let late = rig.session.progress
        rig.model.cancelDownload()
        #expect(rig.model.download == .idle)
        late?(0.9)
        rig.model.startDownload()
        #expect(await eventually { rig.session.count("download") == 2 })
        #expect(rig.model.download == .running(percent: 0))
        rig.session.finishDownload()
        #expect(await eventually { rig.model.state.isModelOnDisk })
        #expect(rig.model.download == .idle)
    }

    @Test("An error: one plain line with what to do, and «Riprova»")
    func failure() async {
        let rig = VoiceRig()
        rig.model.startDownload()
        #expect(await eventually { rig.session.progress != nil })
        rig.session.finishDownload(FakeDownloadError())
        let line = "Download non riuscito: La connessione a Internet è assente. Controlla la connessione e riprova."
        #expect(await eventually { rig.model.download == .failed(line) })
        #expect(OwnerVoiceTexts.downloadTitle(after: rig.model.download) == "Riprova")
        #expect(OwnerVoiceTexts.downloadTitle(after: .idle) == "Scarica il riconoscitore")
        rig.model.startDownload()
        #expect(rig.model.download == .running(percent: 0))
        #expect(await eventually { rig.session.count("download") == 2 })
        // Stopped by something that is not the owner: said too.
        rig.session.finishDownload(CancellationError())
        #expect(await eventually { rig.model.download == .failed(OwnerVoiceTexts.downloadInterrupted) })
    }

    @Test("Without a session it says so")
    func noSession() {
        let rig = VoiceRig(hasSession: false)
        rig.model.startDownload()
        #expect(rig.model.download == .failed(OwnerVoiceTexts.noSession))
    }
}

@Suite("Dimentica la mia voce")
@MainActor
struct ForgetVoiceTests {
    @Test("Kit forgets it: no voice, «Ascolta solo me» off and no longer remembered")
    func forget() {
        let rig = VoiceRig(on)
        rig.model.apply(on)
        rig.model.forget()
        #expect(rig.session.log == ["forget"])
        #expect(rig.model.state == OwnerVoiceState(isModelOnDisk: true))
        #expect(rig.remembered == false)
        #expect(rig.model.problem == nil)
    }

    @Test("An error: one plain line with what to do; gone when it works")
    func failure() {
        let rig = VoiceRig(learned)
        rig.session.forgetError = FakeDownloadError()
        rig.model.forget()
        #expect(rig.model.problem == "Non ho cancellato la tua voce: La connessione a Internet è assente. Riprova.")
        #expect(rig.model.state.isVoiceLearned)
        rig.session.forgetError = nil
        rig.model.forget()
        #expect(rig.model.problem == nil)
    }

    @Test("It asks once, and says what goes")
    func asks() {
        #expect(OwnerVoiceTexts.forget == "Dimentica la mia voce")
        #expect(OwnerVoiceTexts.forgetQuestion == "Dimenticare la tua voce?")
        #expect(OwnerVoiceTexts.forgetConfirm == "Dimentica")
    }
}
