// OnlySkyPlatform — what says that a microphone that was lost may be back: the Mac woke, the owner's login session is in front again or was
// unlocked, the default input device changed (headphones, a microphone plugged in). It only says so: nothing is opened, no permission asked.
import AppKit
import CoreAudio
import Foundation
import Synchronization

public enum MicrophoneSignals {
    /// One word for each, from now until the stream is let go; those not read yet are one.
    public static func mayBeBack() -> AsyncStream<Void> {
        mayBeBack(
            workspace: NSWorkspace.shared.notificationCenter, distributed: DistributedNotificationCenter.default(),
            inputDevice: { InputDeviceChanges.shared.watch($0) }
        )
    }

    /// `inputDevice`: calls what it is given at each change, until what it returns is called.
    static func mayBeBack(
        workspace: NotificationCenter, distributed: NotificationCenter,
        inputDevice: (@escaping @Sendable () -> Void) -> @Sendable () -> Void
    ) -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let signals = [
            (workspace, NSWorkspace.didWakeNotification), (workspace, NSWorkspace.sessionDidBecomeActiveNotification),
            (distributed, Notification.Name("com.apple.screenIsUnlocked")),
        ]
        let observers = signals.map { center, name in
            Observer(center: center, token: center.addObserver(forName: name, object: nil, queue: nil) { _ in continuation.yield() })
        }
        let stopWatching = inputDevice { continuation.yield() }
        continuation.onTermination = { _ in
            observers.forEach { $0.center.removeObserver($0.token) }
            stopWatching()
        }
        return stream
    }

    private struct Observer: @unchecked Sendable {
        let center: NotificationCenter
        let token: any NSObjectProtocol
    }
}

/// CoreAudio's word that the default input device is another. Registered once, for the whole process: a listener block cannot be
/// taken away reliably from Swift.
private final class InputDeviceChanges: Sendable {
    static let shared = InputDeviceChanges()

    private let watchers = Mutex<[UUID: @Sendable () -> Void]>([:])

    private init() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
        let queue = DispatchQueue(label: "OnlySky.InputDeviceChanges")
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue) { [weak self] _, _ in
            self?.watchers.withLock { Array($0.values) }.forEach { $0() }
        }
    }

    func watch(_ changed: @escaping @Sendable () -> Void) -> @Sendable () -> Void {
        let id = UUID()
        watchers.withLock { $0[id] = changed }
        return { [weak self] in self?.watchers.withLock { _ = $0.removeValue(forKey: id) } }
    }
}
