// The Mac's sound: what each key asks of the system, and what it answers when there is nothing to change or to pause.
import AppKit
import CoreGraphics
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("The Mac's sound")
struct SoundKeyTests {
    @Test("the volume moves within its bounds", arguments: [(SoundKey.changeVolume(12), 0.62), (.changeVolume(-12), 0.38), (.changeVolume(100), 1), (.changeVolume(-100), 0), (.setVolume(30), 0.3), (.setVolume(0), 0)])
    func volume(_ key: SoundKey, _ expected: Double) throws {
        let sound = FakeSound()
        #expect(key.perform(on: sound) == .ok)
        #expect(abs(try #require(sound.level) - expected) < 0.001)
        #expect(sound.pressed.isEmpty)
    }

    @Test("muted, then heard again; raising the volume is enough")
    func mute() {
        let sound = FakeSound()
        #expect(SoundKey.mute.perform(on: sound) == .ok)
        #expect(sound.muted)
        #expect(SoundKey.mute.perform(on: sound) == .ok)
        #expect(sound.muted, "it does not toggle")
        #expect(SoundKey.unmute.perform(on: sound) == .ok)
        #expect(!sound.muted)
        #expect(SoundKey.mute.perform(on: sound) == .ok)
        #expect(SoundKey.changeVolume(12).perform(on: sound) == .ok)
        #expect(!sound.muted)
    }

    @Test("an output with no volume says so", arguments: [SoundKey.changeVolume(12), .setVolume(30), .mute, .unmute])
    func noVolume(_ key: SoundKey) {
        guard case .failed(let message) = key.perform(on: FakeSound(level: nil)) else { Issue.record("not failed"); return }
        #expect(message.contains("volume"))
    }

    @Test("the media keys; a pause with nothing playing would start something")
    func media() {
        let sound = FakeSound()
        for key in [SoundKey.pause, .play, .nextTrack, .previousTrack] { #expect(key.perform(on: sound) == .ok) }
        #expect(sound.pressed == [.play, .play, .next, .previous])
        let silent = FakeSound(playing: false)
        #expect(SoundKey.pause.perform(on: silent) != .ok)
        #expect(silent.pressed.isEmpty)
        #expect(SoundKey.play.perform(on: silent) == .ok)
        let unknown = FakeSound(playing: nil)
        #expect(SoundKey.pause.perform(on: unknown) == .ok)
        sound.canPress = false
        #expect(SoundKey.nextTrack.perform(on: sound) != .ok)
    }

    @Test("A call seems to be on: no media key, which may start the last song in it; the volume moves all the same")
    func call() {
        for playing in [true, false, nil] {
            let sound = FakeSound(playing: playing)
            sound.isInCall = true
            for key in [SoundKey.pause, .play, .nextTrack, .previousTrack] {
                guard case .failed(let message) = key.perform(on: sound) else { Issue.record("not failed"); return }
                #expect(message.contains("chiamata"))
            }
            #expect(sound.pressed.isEmpty)
            #expect(SoundKey.changeVolume(12).perform(on: sound) == .ok && SoundKey.mute.perform(on: sound) == .ok)
        }
    }

    @Test("Who listens to a microphone all the time is in no call")
    func listeners() {
        #expect(!SystemSound.mayBeCalling(pid: getpid(), bundleID: "com.example.onlysky"))
        #expect(!SystemSound.mayBeCalling(pid: 1, bundleID: "com.apple.CoreSpeech"))
        #expect(SystemSound.mayBeCalling(pid: 1, bundleID: "us.zoom.xos") && SystemSound.mayBeCalling(pid: 1, bundleID: nil))
    }

    @Test("a media key is the event a keyboard sends, marked as OnlySky's")
    func event() throws {
        for (isDown, state) in [(true, 0xA), (false, 0xB)] {
            let event = try #require(SystemSound.event(.next, isDown: isDown))
            #expect(event.getIntegerValueField(.eventSourceUserData) == SyntheticEventMarker.userData)
            let read = try #require(NSEvent(cgEvent: event))
            #expect(read.type == .systemDefined && read.subtype.rawValue == 8)
            #expect(read.data1 == 17 << 16 | state << 8)
        }
    }

    @Test("whatever is in front, and beside a password field: nothing is posted to an app")
    func anywhere() async {
        let env = FakeActorEnvironment()
        env.secureInput = .secureEventInput
        env.frontmost = nil
        let performer = ActionPerformer(environment: env)
        #expect(await performer.perform(SoundKey.changeVolume(12).action, snapshot: nil) == .ok)
        #expect(env.trace.isEmpty)
    }
}
