// What is to ring, on a Mac whose sound is off: the owner reads so as they set it, and once more if the sound is turned off later. The volume is theirs.
import Foundation
import OnlySkyCore
import OnlySkyModels
import Testing
@testable import OnlySkyKit

@Suite("What will ring, on a Mac whose sound is off")
struct MutedMacTests {
    private static let note = " L'audio del Mac è spento: accendilo, o non mi sentirai."
    private let ring = RingDesk()

    private func mute(_ isMuted: Bool = true) { ring.isMuted.withLock { $0 = isMuted } }

    @Test("The answer says so in the same line, and it is not said again", arguments: [
        "svegliami fra dieci minuti", "timer di dieci minuti", "ricordami fra dieci minuti di chiamare Anna", "avvisami fra dieci minuti",
    ])
    func asItIsSet(_ said: String) async throws {
        let harness = try ring.harness()
        mute()
        await harness.ask(said)
        #expect(harness.events.told.last?.hasSuffix(Self.note) == true && harness.session.alerts.first?.text.contains(Self.note) == false)
        #expect(await ring.staysQuiet())
        #expect(harness.events.told.count == 1)
    }

    @Test("So does the planner's")
    func planned() async throws {
        let harness = try ring.harness(FakePlanner([.setAlert(PlannerAlert(.after(seconds: 600)))]))
        mute()
        await harness.run("ricordami fra dieci minuti di chiamare Anna, se non richiama")
        #expect(harness.events.told.first?.hasSuffix(Self.note) == true)
    }

    @Test("And what is put off, once for all of them")
    func putOff() async throws {
        let harness = try ring.harness()
        await harness.ask("timer di dieci minuti")
        await harness.ask("svegliami fra dieci minuti")
        harness.advance(seconds: 601)
        #expect(await ring.isQuiet(harness, after: 1))
        mute()
        await harness.ask("rimanda di cinque minuti")
        #expect(harness.session.alerts.count == 2)
        #expect(harness.events.told.last?.hasSuffix(Self.note) == true && harness.events.told.last?.components(separatedBy: Self.note).count == 2)
    }

    @Test("Not for what does not ring, nor with OnlySky's own sounds off: the Mac is not even asked", arguments: [
        ("avvisami quando si chiude Mail", true), ("fra dieci minuti apri Mail", true), ("timer di dieci minuti", false),
    ])
    func silent(_ said: String, _ isOn: Bool) async throws {
        let harness = try ring.harness()
        ring.isOn.withLock { $0 = isOn }
        mute()
        await harness.ask(said)
        #expect(await ring.staysQuiet())
        #expect(harness.session.alerts.count == 1 && ring.soundLooks.current == 0)
        #expect(harness.events.told.count == 1 && harness.events.told.last?.contains(Self.note) == false)
    }

    @Test("With OnlySky's own sounds off, only who is to be woken reads so: nothing else is there to do it", arguments: ["svegliami fra dieci minuti", "timer di dieci minuti"])
    func ownSoundsOff(_ said: String) async throws {
        let harness = try ring.harness()
        ring.isOn.withLock { $0 = false }
        await harness.ask(said)
        let note = " I miei suoni sono spenti in Impostazioni › Sicurezza: così non suono."
        #expect(harness.events.told.last?.hasSuffix(note) == said.hasPrefix("svegliami"))
        #expect(harness.session.alerts.first?.text.contains(note) == false)
    }

    @Test("Turned off later it is said once, in writing only, with what would not be heard; the next one that is set starts again")
    func later() async throws {
        let harness = try ring.harness(speaks: true)
        await harness.ask("svegliami fra dieci minuti")
        let line = try #require(harness.session.alerts.first?.text)
        #expect(await ring.staysQuiet())
        #expect(harness.events.told == [line])
        for _ in 0...1 {
            mute()
            #expect(await eventually { harness.events.told.last == line + Self.note })
            #expect(await ring.staysQuiet())
            mute(false)
            #expect(await ring.staysQuiet())
        }
        #expect(harness.events.told.count == 2 && harness.speaker.spoken.isEmpty)
        await harness.ask("timer di venti minuti")
        #expect(await ring.staysQuiet())
        mute()
        #expect(await eventually { harness.events.told.count == 4 })
        #expect(harness.events.told.last?.hasSuffix(line + Self.note) == true && harness.speaker.spoken.isEmpty)
    }

    @Test("With the Mac locked or its display off, once somebody is back", arguments: [true, false])
    func nobodyThere(_ isLocked: Bool) async throws {
        let harness = try ring.harness()
        await harness.ask("svegliami fra dieci minuti")
        #expect(await ring.staysQuiet())
        let isAway = { (isAway: Bool) in
            if isLocked { ring.desk.isLocked.withLock { $0 = isAway } } else { ring.isDisplayOn.withLock { $0 = !isAway } }
        }
        isAway(true)
        mute()
        #expect(await ring.staysQuiet())
        #expect(harness.events.told.count == 1 && harness.session.shared.withLock { $0.alerts.unread.isEmpty })
        isAway(false)
        #expect(await eventually { harness.events.told.count == 2 })
        #expect(harness.events.told.last?.hasSuffix(Self.note) == true)
    }
}
