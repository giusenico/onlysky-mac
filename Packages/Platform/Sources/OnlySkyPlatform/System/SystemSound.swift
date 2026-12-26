// The Mac's sound (`SoundKey`): the volume of the output in use, set through CoreAudio, and the media keys of a keyboard, which macOS hands to
// whatever plays or played last. Neither needs a permission that OnlySky does not have already.
import AppKit
import CoreAudio
import AudioToolbox
import OnlySkyContract

/// What the system says and does about sound, faked in tests.
protocol SoundSystem: Sendable {
    /// 0...1; nil: the output has none to set (many displays).
    func volume() -> Double?
    func setVolume(_ volume: Double) -> Bool
    func setMuted(_ muted: Bool) -> Bool
    /// Another process sends sound out. Nil: not known.
    func isPlaying() -> Bool?
    /// Another process has the microphone, as in a call: what sounds may be a voice, and nothing that a media key could pause.
    func seemsInCall() -> Bool
    /// Down and up. False: it could not be posted.
    func press(_ key: MediaKey) -> Bool
}

/// The values of `NX_KEYTYPE_…` (IOKit, `ev_keymap.h`).
enum MediaKey: Int32, Sendable { case play = 16, next = 17, previous = 18 }

extension SoundKey {
    func perform(on sound: some SoundSystem) -> ActionOutcome {
        switch self {
        case .changeVolume(let points):
            guard let volume = sound.volume() else { return Self.noVolume }
            return Self.set(volume + Double(points) / 100, on: sound)
        case .setVolume(let percent): return Self.set(Double(percent) / 100, on: sound)
        case .mute, .unmute: return sound.setMuted(self == .mute) ? .ok : Self.noVolume
        case .pause:
            // The key is the same that starts: with nothing playing it would start the last song.
            guard sound.isPlaying() != false || sound.seemsInCall() else { return .failed(tr("non c'è niente in riproduzione", "nothing is playing")) }
            return press(.play, on: sound)
        case .play: return press(.play, on: sound)
        case .nextTrack: return press(.next, on: sound)
        case .previousTrack: return press(.previous, on: sound)
        }
    }

    /// Raised, it is heard again, as with the keys of a keyboard.
    private static func set(_ volume: Double, on sound: some SoundSystem) -> ActionOutcome {
        let volume = min(max(volume, 0), 1)
        guard sound.setVolume(volume) else { return noVolume }
        if volume > 0 { _ = sound.setMuted(false) }
        return .ok
    }

    private func press(_ key: MediaKey, on sound: some SoundSystem) -> ActionOutcome {
        guard !sound.seemsInCall() else { return .failed(tr("sembra che ci sia una chiamata in corso: potrei far partire della musica", "a call seems to be on: I might start some music")) }
        return sound.press(key) ? .ok : .failed(tr("il Mac non ha preso il comando per la musica", "the Mac didn’t take the music command"))
    }

    private static var noVolume: ActionOutcome {
        .failed(tr("il volume di questa uscita audio non si può cambiare da qui", "the volume of this sound output can’t be changed from here"))
    }
}

struct SystemSound: SoundSystem {
    // MARK: - Volume

    func volume() -> Double? {
        guard let output = Self.output(), let volume: Float32 = Self.read(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, of: output, scope: kAudioDevicePropertyScopeOutput, initial: 0) else { return nil }
        return Double(volume)
    }

    func setVolume(_ volume: Double) -> Bool {
        Self.output().map { Self.write(Float32(volume), to: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, of: $0) } ?? false
    }

    func setMuted(_ muted: Bool) -> Bool {
        Self.output().map { Self.write(UInt32(muted ? 1 : 0), to: kAudioDevicePropertyMute, of: $0) } ?? false
    }

    private static func output() -> AudioObjectID? {
        let device: AudioObjectID? = read(kAudioHardwarePropertyDefaultOutputDevice, of: AudioObjectID(kAudioObjectSystemObject), initial: AudioObjectID(kAudioObjectUnknown))
        return device == AudioObjectID(kAudioObjectUnknown) ? nil : device
    }

    // MARK: - What plays

    func isPlaying() -> Bool? {
        Self.processes()?.contains { Self.runs($0, kAudioProcessPropertyIsRunningOutput) && Self.pid($0) != getpid() }
    }

    func seemsInCall() -> Bool {
        Self.processes()?.contains { process in
            Self.runs(process, kAudioProcessPropertyIsRunningInput) && Self.pid(process).map { Self.mayBeCalling(pid: $0, bundleID: Self.bundleID(process)) } == true
        } ?? false
    }

    /// Not OnlySky, which listens too, nor what waits for «Ehi Siri».
    static func mayBeCalling(pid: pid_t, bundleID: String?) -> Bool {
        pid != getpid() && !["com.apple.CoreSpeech", "com.apple.assistantd"].contains(bundleID)
    }

    private static func processes() -> [AudioObjectID]? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return nil }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.stride)
        return AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr ? processes : nil
    }

    private static func runs(_ process: AudioObjectID, _ way: AudioObjectPropertySelector) -> Bool {
        let isRunning: UInt32? = read(way, of: process, initial: 0)
        return isRunning == 1
    }

    /// Nil: it is gone.
    private static func pid(_ process: AudioObjectID) -> pid_t? { read(kAudioProcessPropertyPID, of: process, initial: 0) }

    private static func bundleID(_ process: AudioObjectID) -> String? {
        var address = address(kAudioProcessPropertyBundleID), name: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        return AudioObjectGetPropertyData(process, &address, 0, nil, &size, &name) == noErr ? name?.takeRetainedValue() as String? : nil
    }

    func press(_ key: MediaKey) -> Bool {
        guard CGPreflightPostEventAccess() else { return false }
        let events = [true, false].compactMap { Self.event(key, isDown: $0) }
        guard events.count == 2 else { return false }
        for event in events { event.post(tap: .cghidEventTap) }
        return true
    }

    /// Not posted.
    static func event(_ key: MediaKey, isDown: Bool) -> CGEvent? {
        let state = isDown ? 0xA : 0xB
        let event = NSEvent.otherEvent(
            with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)), timestamp: 0, windowNumber: 0, context: nil,
            subtype: 8, data1: Int(key.rawValue) << 16 | state << 8, data2: -1
        )?.cgEvent
        event?.setIntegerValueField(.eventSourceUserData, value: SyntheticEventMarker.userData)
        return event
    }

    // MARK: - CoreAudio

    private static func address(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<Value: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, of object: AudioObjectID, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, initial: Value) -> Value? {
        var address = address(selector, scope: scope), value = initial, size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func write<Value: BitwiseCopyable>(_ value: Value, to selector: AudioObjectPropertySelector, of device: AudioObjectID) -> Bool {
        var address = address(selector, scope: kAudioDevicePropertyScopeOutput), value = value, settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue else { return false }
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Value>.size), &value) == noErr
    }
}
