// OnlySkyAppCore — what an alert may make heard (`SettingsModel.approvalSound`, `alertVoice`): read by the session as each one goes off, from any
// thread, so that a change rebuilds nothing.
import Foundation

public final class AlertChoices: @unchecked Sendable {
    private let lock = NSLock()
    private var sound: Bool
    private var voice: Bool

    init(sound: Bool, voice: Bool) { (self.sound, self.voice) = (sound, voice) }

    func set(sound: Bool) { lock.withLock { self.sound = sound } }
    func set(voice: Bool) { lock.withLock { self.voice = voice } }

    public var isSoundOn: Bool { lock.withLock { sound } }
    public var isVoiceOn: Bool { lock.withLock { voice } }
}
