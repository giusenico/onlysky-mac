// Learning the owner's voice through the open microphone, on the real `VoiceIdentifier` with a model made of numbers. The
// sentences said meanwhile are for the voice only: no command, no judge, no journal. Stop words and the double Escape still work.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit
@testable import OnlySkySpeech

/// A session whose voice is learned from `recording`s, which all read as `text`.
private struct Learning {
    let rig: ListeningRig
    let judge: FakeJudge
    let disk: VoiceOnDisk
    let events = Locked<[VoiceEnrolmentEvent]>([])
    let ended = Latch()

    static func make(
        _ disk: VoiceOnDisk = VoiceOnDisk(), texts: [String] = [], text: String = "OnlySky, apri Safari", listening: Bool = false, listener: FakeListener = FakeListener(),
        planner: any VisionPlanning = FakePlanner([], outcome: .done(summary: "Ecco."))
    ) async throws -> Learning {
        let judge = FakeJudge([.forAssistant])
        let rig = try await ListeningRig.make(
            texts, judge: judge, mode: .act, reader: FakeReader(PlannerSample.snapshot()), confirm: true,
            escalation: testEscalation(planner, runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), pushToTalkText: text, listener: listener,
            switchOn: listening, spokenReplies: false, capturer: FakeCapturer(frame: PlannerSample.frame), voices: disk.identifier
        )
        return Learning(rig: rig, judge: judge, disk: disk)
    }

    func begin(waitUntilReady: Bool = true) async {
        let stream = rig.session.beginVoiceEnrolment()
        let (events, ended) = (events, ended)
        Task {
            for await event in stream { events.withLock { $0.append(event) } }
            ended.signal()
        }
        if waitUntilReady { #expect(await eventually { events.current == [.ready] }) }
    }

    /// Says one sentence and waits for what becomes of it.
    func say(_ seconds: Double, loudness: Float = 0.2) async -> VoiceEnrolmentEvent? {
        let before = events.current.count
        rig.listener.hear(samples: VoiceOnDisk.recording(seconds: seconds, loudness: loudness))
        _ = await eventually { events.current.count > before }
        return events.current.dropFirst(before).first
    }

    var savedVoice: OwnerVoice? { VoiceprintStore(url: disk.store.url).load() }

    /// Nothing said was taken for words to OnlySky.
    func nothingElseHappened() -> Bool {
        judge.calls.isEmpty && rig.harness.journal.records.isEmpty && rig.events.heard.isEmpty && rig.events.ignoredSpeech.isEmpty
            && rig.events.voiceNotices.isEmpty && rig.harness.actor.performed.isEmpty
    }
}

@Suite("Learning the owner's voice")
struct VoiceEnrolmentTests {
    @Test("Five sentences: learned, saved for this user only, and the microphone as it was", arguments: [false, true])
    func learned(listening: Bool) async throws {
        let learning = try await Learning.make(listening: listening)
        #expect(learning.rig.session.voiceState == OwnerVoiceState(isModelOnDisk: true))
        await learning.begin()
        #expect(learning.rig.session.isContinuousListening)
        #expect(learning.disk.engine.loads.current == 1)
        for count in 1...4 { #expect(await learning.say(3) == .accepted(count, of: 5)) }
        #expect(learning.savedVoice == nil) // only when complete
        #expect(await learning.say(3) == .accepted(5, of: 5))
        #expect(await eventually { learning.ended.isOpen })
        #expect(learning.events.current.last == .learned)
        #expect(learning.events.current.count == 7)

        #expect(learning.savedVoice != nil)
        let permissions = try FileManager.default.attributesOfItem(atPath: learning.disk.store.url.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
        #expect(learning.rig.session.voiceState == OwnerVoiceState(isModelOnDisk: true, isVoiceLearned: true))
        #expect(await eventually { learning.rig.events.voiceStates.last?.isVoiceLearned == true })
        #expect(await eventually { learning.rig.session.isContinuousListening == listening })
        #expect(learning.nothingElseHappened())
        #expect(learning.disk.engine.downloads.current == 0)

        if listening {
            // The next sentence is a command again, and it is known whose it is.
            learning.rig.listener.hear(samples: VoiceOnDisk.recording(seconds: 3))
            #expect(await learning.rig.events.waitForTurns(1))
            #expect(learning.rig.harness.journal.details.last??.speaker == "owner")
        } else {
            #expect(await eventually { learning.rig.listener.calls.last == .stop })
        }
    }

    @Test("What is wrong with a sentence is said, and it does not count; short ones are asked for more")
    func refused() async throws {
        let learning = try await Learning.make()
        await learning.begin()
        #expect(await learning.say(1) == .refused(Messages.enrolmentRefused(.tooShort)))
        #expect(await learning.say(3, loudness: 0.001) == .refused(Messages.enrolmentRefused(.tooQuiet)))
        for count in 1...2 { #expect(await learning.say(2) == .accepted(count, of: 5)) }
        learning.disk.engine.voice.withLock { $0 = [0, 1, 0, 0] }
        #expect(await learning.say(2) == .refused(Messages.enrolmentRefused(.unlikeTheOthers)))
        learning.disk.engine.voice.withLock { $0 = [1, 0, 0, 0] }
        for count in 3...4 { #expect(await learning.say(2) == .accepted(count, of: 5)) }
        // Five of two seconds are not twelve: one more.
        #expect(await learning.say(2) == .accepted(5, of: 6))
        #expect(await learning.say(3) == .accepted(6, of: 6))
        #expect(await eventually { learning.events.current.last == .learned })
        #expect(learning.nothingElseHappened())
    }

    @Test("«Annulla», or the window gone: everything as it was, the voice learned before too", arguments: [true, false], [true, false])
    func cancelled(byStream: Bool, listening: Bool) async throws {
        let disk = VoiceOnDisk()
        try disk.identifier.saveVoice(VoiceOnDisk.aVoice)
        let learning = try await Learning.make(disk, listening: listening)
        if byStream {
            var stream: AsyncStream<VoiceEnrolmentEvent>? = learning.rig.session.beginVoiceEnrolment()
            #expect(await eventually { learning.rig.session.isContinuousListening })
            #expect(stream != nil)
            stream = nil
        } else {
            await learning.begin()
            #expect(await learning.say(3) == .accepted(1, of: 5))
            await learning.rig.session.endVoiceEnrolment()
            #expect(await eventually { learning.ended.isOpen })
            #expect(learning.events.current == [.ready, .accepted(1, of: 5)])
        }
        #expect(await eventually { learning.rig.session.shared.withLock { $0.enrolment == nil } })
        #expect(await eventually { learning.rig.session.isContinuousListening == listening })
        #expect(learning.savedVoice == VoiceOnDisk.aVoice)
        #expect(learning.nothingElseHappened())
        // Nothing to end: nothing happens.
        await learning.rig.session.endVoiceEnrolment()
        #expect(learning.rig.session.isContinuousListening == listening)
        if listening {
            learning.rig.listener.hear(samples: VoiceOnDisk.recording(seconds: 3))
            #expect(await learning.rig.events.waitForTurns(1))
        }
    }

    @Test("A sentence under way when it ends is dropped with it, not taken for a command")
    func underWay() async throws {
        let learning = try await Learning.make(listening: true)
        await learning.begin()
        let before = learning.rig.listener.calls.count
        await learning.rig.session.endVoiceEnrolment()
        #expect(await eventually { Array(learning.rig.listener.calls.dropFirst(before)) == [.mute(true), .mute(false)] })
    }

    @Test("A stop word ends it, and the running task as ever", arguments: ["Fermati.", "Annulla.", "Smetti di ascoltare."])
    func stopWord(word: String) async throws {
        let (started, go) = (Latch(), Latch())
        let planner = FakePlanner([.call { started.signal(); await go.wait() }], outcome: .done(summary: "Ok."))
        let learning = try await Learning.make(texts: [word], listening: true, planner: planner)
        let stopsListening = word.contains("ascoltare")
        let turn = Task { await learning.rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { started.isOpen })
        await learning.begin()
        learning.rig.listener.hear(0)
        #expect(await eventually { learning.ended.isOpen })
        #expect(learning.events.current == [.ready, .failed(Messages.enrolmentStopped)])
        #expect(await eventually { learning.rig.session.isContinuousListening == !stopsListening })
        if stopsListening { go.signal() }
        #expect(await finishes(turn))
        #expect((learning.rig.harness.journal.records.first?.error == Messages.stoppedByVoice) == !stopsListening)
        #expect(learning.savedVoice == nil)
        go.signal()
    }

    @Test("A stop word heard in a partial stops the task at once; the sentence forming never reaches the bar nor holds the task")
    func partials() async throws {
        let (started, go) = (Latch(), Latch())
        let planner = FakePlanner([.call { started.signal(); await go.wait() }], outcome: .done(summary: "Ok."))
        let learning = try await Learning.make(texts: ["Fermati."], listening: true, planner: planner)
        let turn = Task { await learning.rig.session.handle(utterance: Sample.modelUtterance) }
        #expect(await eventually { started.isOpen })
        await learning.begin()
        #expect(await learning.rig.sayPartial("OnlySky, apri Safari", segment: 1, stable: true))
        #expect(learning.rig.session.shared.withLock { $0.speechHold == nil })
        #expect(learning.rig.events.speechPartials.isEmpty)
        #expect(!learning.rig.listener.partialCalls.contains(.closeEarly(1)))
        #expect(await learning.rig.sayPartial("Fermati", segment: 2))
        #expect(await finishes(turn))
        learning.rig.listener.hear(0)
        #expect(await eventually { learning.events.current.last == .failed(Messages.enrolmentStopped) })
        #expect(learning.rig.events.speechPartials.isEmpty)
        go.signal()
    }

    @Test("The double Escape ends it and leaves the microphone off; so do the switch by hand and a microphone that goes away")
    func microphoneOff() async throws {
        for way in 0..<3 {
            let learning = try await Learning.make(listening: true)
            await learning.begin()
            switch way {
            case 0: learning.rig.harness.input.send(.doubleEscape)
            case 1: try await learning.rig.session.setContinuousListening(false)
            default:
                learning.rig.listener.startError.withLock { $0 = ContinuousListeningError.modelNotReady }
                learning.rig.listener.endOnItsOwn()
            }
            #expect(await eventually { learning.ended.isOpen })
            #expect(learning.events.current == [.ready, .failed(Messages.enrolmentMicrophoneOff)])
            #expect(await eventually { learning.rig.session.shared.withLock { $0.enrolment == nil } })
            #expect(!learning.rig.session.isContinuousListening)
        }
    }

    @Test("It cannot begin: why, and nothing touched")
    func cannotBegin() async throws {
        let none = Harness()
        #expect(await Array(none.session.beginVoiceEnrolment()) == [.failed(Messages.speakerUnavailable)])

        let noModel = try await Learning.make(VoiceOnDisk(FakeVoiceEngine(isCached: false)))
        await noModel.begin(waitUntilReady: false)
        #expect(await eventually { noModel.events.current == [.failed(Messages.voiceModelFirst)] })
        #expect(noModel.rig.listener.calls.isEmpty)
        #expect(noModel.disk.engine.downloads.current == 0)

        let deaf = try await Learning.make(listener: FakeListener(startError: FakeError(message: "microfono occupato")))
        await deaf.begin(waitUntilReady: false)
        #expect(await eventually { deaf.ended.isOpen })
        guard case .failed(let reason)? = deaf.events.current.last else { return #expect(Bool(false)) }
        #expect(reason.contains("microfono occupato"))
        #expect(deaf.rig.session.shared.withLock { $0.enrolment == nil })
    }

    @Test("It cannot be saved: said, and nothing is learned")
    func cannotSave() async throws {
        let learning = try await Learning.make()
        // A file where the folder should be.
        try Data().write(to: learning.disk.folder)
        await learning.begin()
        for _ in 1...5 { _ = await learning.say(3) }
        #expect(await eventually { learning.ended.isOpen })
        guard case .failed(let reason)? = learning.events.current.last else { return #expect(Bool(false)) }
        #expect(reason.contains("non riesco a salvare la voce"))
        #expect(!learning.rig.session.voiceState.isVoiceLearned)
        #expect(!learning.rig.session.isContinuousListening)
    }

    @Test("Begun again: the first one ends, the second learns from the start")
    func again() async throws {
        let learning = try await Learning.make()
        await learning.begin()
        #expect(await learning.say(3) == .accepted(1, of: 5))
        let second = Learning(rig: learning.rig, judge: learning.judge, disk: learning.disk)
        await second.begin()
        #expect(await eventually { learning.events.current.last == .failed(Messages.enrolmentReplaced) })
        #expect(await second.say(3) == .accepted(1, of: 5))
        await second.rig.session.endVoiceEnrolment()
        #expect(!second.rig.session.isContinuousListening) // off before the first one
    }

    @Test("The live identifier: reads its file only when asked, once; a file that goes away is a voice not learned")
    func identifier() async throws {
        let disk = VoiceOnDisk()
        #expect(!disk.identifier.isVoiceLearned)
        #expect(!FileManager.default.fileExists(atPath: disk.folder.path))
        try disk.store.save(VoiceOnDisk.aVoice) // as another launch did
        #expect(disk.identifier.isVoiceLearned)
        #expect(!disk.identifier.isReady)
        await #expect(throws: SpeechModelError.notPrepared) { try await disk.identifier.identify(SpeechSegment(samples: VoiceOnDisk.recording(seconds: 3))) }
        try await disk.identifier.prepare()
        let owner = try await disk.identifier.identify(SpeechSegment(samples: VoiceOnDisk.recording(seconds: 3)))
        #expect(owner.verdict == .owner)
        #expect(owner.similarity == 1)
        disk.engine.voice.withLock { $0 = [0, 1, 0, 0] }
        let other = try await disk.identifier.identify(SpeechSegment(samples: VoiceOnDisk.recording(seconds: 3)))
        #expect(other.verdict == .other)
        #expect(other.similarity == 0)
        #expect(abs(other.speechSeconds - 3) < 0.2)
        await #expect(throws: SpeakerRecognizerError.tooLittleSpeech) { try await disk.identifier.identify(SpeechSegment(samples: [0.1])) }
        try FileManager.default.removeItem(at: disk.store.url)
        #expect(!disk.identifier.isVoiceLearned)
        try disk.identifier.saveVoice(VoiceOnDisk.aVoice)
        #expect(disk.identifier.isVoiceLearned)
        try disk.identifier.forgetVoice()
        #expect(!disk.identifier.isVoiceLearned && disk.store.load() == nil)
        #expect(disk.engine.downloads.current == 0)
    }

    @Test("The live one: the voice's file beside the journal, and only the app has it")
    func live() {
        #expect(LiveComposition.voiceFile.path.hasSuffix("/Library/Application Support/OnlySky/voice.json"))
        #expect(LiveComposition.voiceModelDownloadDescription.contains("29 MB"))
        #expect(LiveComposition.voiceModelDownloadDescription.contains("Hugging Face"))
    }
}

private extension Array where Element == VoiceEnrolmentEvent {
    init(_ stream: AsyncStream<VoiceEnrolmentEvent>) async {
        self = []
        for await event in stream { append(event) }
    }
}
