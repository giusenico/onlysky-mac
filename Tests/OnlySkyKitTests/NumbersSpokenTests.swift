// The numbers over the controls by the open microphone and the talk key: at once, with no judge, and never a number that people say to each other.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

private func make(_ texts: [String], judge: FakeJudge = FakeJudge([.unknown]), screen: NumbersScreen = NumbersScreen(numbered), pushToTalk: String = "due", speaks: Bool = false) async throws -> ListeningRig {
    try await ListeningRig.make(
        texts, judge: judge, mode: .act, pushToTalkText: pushToTalk, spokenReplies: speaks, frontWindow: screen,
        wiring: {
            $0.ui = screen
            $0.gate = SafetyGate(policy: SafetyPolicy(profile: .relaxed))
        }, tuning: { $0.numbersPollMs = 10 }
    )
}

@Suite("Numbers over the controls, by voice")
struct NumbersSpokenTests {
    @Test("«Mostra i numeri», «due»: both at once, nobody is asked", arguments: [("Mostra i numeri.", "Due."), ("Show numbers", "Two"), ("Mostra i numeri", "Clicca il 2.")])
    func atOnce(_ show: String, _ pick: String) async throws {
        let judge = FakeJudge([.notForAssistant])
        let rig = try await make([show, pick], judge: judge)
        await rig.hear(0)
        #expect(await eventually { rig.events.numbersUp == [5] })
        #expect(await rig.hearTurn(1))
        #expect(rig.harness.actor.performed == [.press(2)] && judge.calls.isEmpty)
        #expect(rig.events.numbersUp == [5, 0])
    }

    @Test("With no numbers up a number alone is nothing")
    func aloneIsNothing() async throws {
        let rig = try await make(["Due."])
        #expect(await rig.hearIgnored(0))
        #expect(rig.harness.actor.performed.isEmpty && rig.events.records.isEmpty)
    }

    @Test("While people talk to each other a number is theirs, unless OnlySky is named")
    func peopleTalk() async throws {
        let rig = try await make(["Mostra i numeri", "Due.", "OnlySky, due."])
        await rig.hear(0)
        #expect(await eventually { rig.events.numbersUp == [5] })
        let now = rig.session.timing.now()
        rig.session.shared.withLock { $0.openMic.peopleTalkingAt = now }
        #expect(await rig.hearIgnored(1))
        #expect(rig.harness.actor.performed.isEmpty && rig.events.numbersUp == [5])
        #expect(await rig.hearTurn(2))
        #expect(rig.harness.actor.performed == [.press(2)])
    }

    @Test("While people talk «mostra i numeri» is the judge's to say", arguments: [(AddresseeVerdict.forAssistant, [5]), (.notForAssistant, [])])
    func judged(_ verdict: AddresseeVerdict, _ up: [Int]) async throws {
        let judge = FakeJudge([verdict])
        let rig = try await make(["Mostra i numeri"], judge: judge)
        let now = rig.session.timing.now()
        rig.session.shared.withLock { $0.openMic.peopleTalkingAt = now }
        await rig.hear(0)
        #expect(judge.calls.count == 1)
        #expect(await eventually { rig.events.numbersUp == up && rig.events.ignoredSpeech.count == (up.isEmpty ? 1 : 0) })
    }

    @Test("A number that is not there: said, and the numbers stay")
    func notThere() async throws {
        let rig = try await make(["Mostra i numeri", "Dodici."])
        await rig.hear(0)
        #expect(await eventually { rig.events.numbersUp == [5] })
        await rig.hear(1)
        #expect(await eventually { rig.events.asides.last?.text == "Non c'è il numero 12." })
        #expect(rig.events.numbersUp == [5] && rig.events.records.isEmpty)
    }

    @Test("Said aloud too when replies are: why there are none, or not that one. Not what is only good to know, nor that they have gone")
    func refusedAloud() async throws {
        let screen = NumbersScreen([numbered[3]])
        let rig = try await make(["Mostra i numeri", "Mostra i numeri", "Dodici.", "Altri numeri", "Tieni i numeri", "Nascondi i numeri"], screen: screen, speaks: true)
        var said: [String] = []
        func hears(_ index: Int, _ line: String) async {
            await rig.hear(index)
            said.append(line)
            #expect(await eventually { rig.harness.speaker.spoken == said && rig.session.shared.withLock { $0.openMic.speaking == 0 } }, "\(line)")
            #expect(rig.events.asides.last?.text == line)
        }
        await hears(0, "Qui non trovo niente da premere.")
        screen.show(numbered)
        await rig.hear(1)
        #expect(await eventually { rig.events.numbersUp == [5] })
        await hears(2, "Non c'è il numero 12.")
        await hears(3, "Non ce ne sono altri.")
        await rig.hear(4)
        #expect(await eventually { rig.events.asides.last?.text == Messages.numbersKept })
        rig.harness.advance(seconds: 121)
        #expect(await eventually { rig.events.numbersUp == [5, 0] })
        #expect(rig.harness.speaker.spoken == said)
    }

    @Test("Heard so far: the number shows on the bar and the sentence closes sooner; «venti» may go on")
    func partials() async throws {
        let rig = try await make([])
        rig.listener.sayPartial("mostra i numeri", segment: 1, covers: true)
        #expect(await eventually { rig.listener.partialCalls.contains(.closeEarly(1)) })
        await rig.session.handle(utterance: "mostra i numeri")
        #expect(await eventually { rig.events.numbersUp == [5] })
        rig.listener.sayPartial("venti", segment: 2, covers: true)
        #expect(await eventually { rig.listener.partialCalls.contains(.closeLikely(2)) })
        rig.listener.sayPartial("ventidue", segment: 2, covers: true)
        #expect(await eventually { rig.listener.partialCalls.contains(.closeEarly(2)) })
        #expect(rig.events.all.contains(.partial("ventidue")))
    }

    @Test("Said just after they were drawn again, it was read off the ones before: nothing is pressed")
    func justChanged() async throws {
        let screen = NumbersScreen(numbered)
        let rig = try await make(["Mostra i numeri", "Tre.", "Tre."], screen: screen)
        await rig.hear(0)
        #expect(await eventually { rig.events.numbersUp == [5] })
        screen.show(Array(numbered.dropFirst(2)))
        rig.harness.advance(seconds: 2)
        #expect(await eventually { rig.events.numbersUp == [5, 3] })
        await rig.hear(1)
        #expect(await eventually { rig.events.asides.last?.text == "I numeri sono appena cambiati: ridimmi quale." })
        #expect(rig.harness.actor.performed.isEmpty)
        rig.harness.advance(seconds: 1)
        #expect(await rig.hearTurn(2))
        #expect(rig.harness.actor.performed == [.press(6)])
    }

    @Test("With the talk key: shown, pressed")
    func talkKey() async throws {
        let rig = try await make(["Mostra i numeri"])
        await rig.hear(0)
        #expect(await eventually { rig.events.numbersUp == [5] })
        await rig.harness.speak()
        #expect(await rig.events.waitForTurns(1))
        #expect(rig.harness.actor.performed == [.press(2)])
    }

    @Test("On a locked Mac there are none")
    func locked() async throws {
        let screen = NumbersScreen(numbered)
        let rig = try await ListeningRig.make(
            ["Mostra i numeri"], mode: .act, spokenReplies: false, frontWindow: screen, screenIsLocked: { true }, wiring: { $0.ui = screen }
        )
        #expect(await rig.hearIgnored(0))
        #expect(rig.events.numbers.isEmpty)
    }
}
