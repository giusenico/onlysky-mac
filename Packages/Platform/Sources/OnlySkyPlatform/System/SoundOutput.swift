import AudioToolbox
import CoreAudio

/// Whether what the Mac says can be heard at all.
public enum SoundOutput {
    /// The output in use is muted, or its volume is at zero. One that cannot say (many external screens and speakers) is taken to be on.
    public static var isSilent: Bool {
        guard let device: AudioObjectID = value(kAudioHardwarePropertyDefaultOutputDevice, of: AudioObjectID(kAudioObjectSystemObject), scope: kAudioObjectPropertyScopeGlobal) else { return false }
        return isSilent(
            mute: value(kAudioDevicePropertyMute, of: device, scope: kAudioObjectPropertyScopeOutput),
            volume: value(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, of: device, scope: kAudioObjectPropertyScopeOutput)
        )
    }

    /// Another program has the microphone, as in a call.
    public static var seemsInCall: Bool { SystemSound().seemsInCall() }

    static func isSilent(mute: UInt32?, volume: Float32?) -> Bool { mute == 1 || volume == 0 }

    private static func value<Value: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, of object: AudioObjectID, scope: AudioObjectPropertyScope) -> Value? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<Value>.size)
        return withUnsafeTemporaryAllocation(of: Value.self, capacity: 1) { buffer in
            guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, buffer.baseAddress!) == noErr, size == UInt32(MemoryLayout<Value>.size) else { return nil }
            return buffer[0]
        }
    }
}
