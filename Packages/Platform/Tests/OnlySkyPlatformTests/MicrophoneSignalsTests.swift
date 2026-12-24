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
