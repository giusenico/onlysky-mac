// What says that a lost microphone may be back. The notification centres and the audio system are the test's own.
import AppKit
import Foundation
import Synchronization
import Testing
@testable import OnlySkyPlatform

@Suite("The microphone may be back")
struct MicrophoneSignalsTests {
    /// Stands for CoreAudio: keeps whom to tell.
    private final class FakeDevices: Sendable {
        let told = Mutex<(@Sendable () -> Void)?>(nil)
        func watch(_ changed: @escaping @Sendable () -> Void) -> @Sendable () -> Void {
            told.withLock { $0 = changed }
            return { [self] in told.withLock { $0 = nil } }
        }
    }

    @Test("Wake, the owner's session in front again, unlock, another input device: one word each; nothing is watched once nobody reads")
    func signals() async {
        let (workspace, distributed, devices) = (NotificationCenter(), NotificationCenter(), FakeDevices())
        let reader = Task {
            var heard = 0
            let words = MicrophoneSignals.mayBeBack(workspace: workspace, distributed: distributed, inputDevice: { devices.watch($0) })
            let say: [() -> Void] = [
                { workspace.post(name: NSWorkspace.didWakeNotification, object: nil) },
                { workspace.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil) },
                { distributed.post(name: Notification.Name("com.apple.screenIsUnlocked"), object: nil) },
                { devices.told.withLock { $0 }?() },
            ]
            var iterator = words.makeAsyncIterator()
            for word in say {
                word()
                if await iterator.next() != nil { heard += 1 }
            }
            return heard
        }
        #expect(await reader.value == 4)
        // The stream went with its reader.
        #expect(devices.told.withLock { $0 == nil })
    }

    @Test("The real system can be asked, and let go")
    func live() { _ = MicrophoneSignals.mayBeBack() }
}

@Suite("The screen may have changed")
struct ScreenSignalsTests {
    private final class Heard: Sendable { let count = Mutex(0) }

    @Test("Another app or desktop, the display and the lock, each way: one word each; nothing is heard once nobody reads")
    func signals() async {
        let (workspace, distributed) = (NotificationCenter(), NotificationCenter())
        let words = ScreenSignals.mayHaveChanged(workspace: workspace, distributed: distributed)
        let reader = Task {
            var iterator = words.makeAsyncIterator()
            var heard = 0
            for name in [
                NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.screensDidSleepNotification,
                NSWorkspace.screensDidWakeNotification,
            ] {
                workspace.post(name: name, object: nil)
                if await iterator.next() != nil { heard += 1 }
            }
            for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
                distributed.post(name: Notification.Name(name), object: nil)
                if await iterator.next() != nil { heard += 1 }
            }
            return heard
        }
        #expect(await reader.value == 6)
    }

    @Test("An observer that is stopped hears no more")
    func stops() {
        let (center, heard) = (NotificationCenter(), Heard())
        let name = Notification.Name("x")
        let observer = SignalObserver([(center, name)]) { heard.count.withLock { $0 += 1 } }
        center.post(name: name, object: nil)
        observer.stop()
        center.post(name: name, object: nil)
        #expect(heard.count.withLock { $0 } == 1)
    }

    @Test("The talk key's tap is looked at as soon as the display is back or the Mac unlocked, though the next look was a minute away")
    func tapAfterTheDark() async {
        let (workspace, distributed, looks) = (NotificationCenter(), NotificationCenter(), Heard())
        let (looked, continuation) = AsyncStream.makeStream(of: Void.self)
        let watch = TapWatch(workspace: workspace, distributed: distributed, seconds: { 60 }) {
            looks.count.withLock { $0 += 1 }
            continuation.yield()
        }
        let giveUp = Task {
            try await Task.sleep(for: .seconds(5))
            continuation.finish()
        }
        var iterator = looked.makeAsyncIterator()
        for (center, name) in [
            (workspace, NSWorkspace.screensDidWakeNotification), (workspace, NSWorkspace.sessionDidBecomeActiveNotification),
            (distributed, Notification.Name("com.apple.screenIsUnlocked")),
        ] {
            center.post(name: name, object: nil)
            _ = await iterator.next()
        }
        giveUp.cancel()
        #expect(looks.count.withLock { $0 } == 3)
        watch.stop()
    }

    @Test("The real system can be asked, and let go; the lid says something without a permission")
    func live() {
        _ = ScreenSignals.mayHaveChanged()
        _ = DisplayPower.lidIsClosed
        #expect(EventTapMonitor.checkSeconds(isDark: false) == 5 && EventTapMonitor.checkSeconds(isDark: true) == 60)
    }
}
