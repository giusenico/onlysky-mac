// OnlySkyAppCore — the two sounds of OnlySky, played as alerts, so at the alert volume (at zero, nothing) and with the screen flash of those who asked
// macOS for it.
//
// - The soft one, for an owner who is not looking at the screen (the approval panel, the line of an alert): the Mac's own «Tink». It lasts a few
//   hundredths of a second: the open microphone keeps a sentence only from 0.3 s of voice on.
// - The one that rings, for a timer or a wake-up call: «Hero», the loudest of the Mac's own and none of the sounds that an alert may wait for. It is
//   long enough to be heard as something: the microphone is muted for it (`Session+Ring`).
import AudioToolbox
import Foundation

@MainActor
public enum AlertSound {
    nonisolated static let file = URL(fileURLWithPath: "/System/Library/Sounds/Tink.aiff")
    nonisolated static let ringFile = URL(fileURLWithPath: "/System/Library/Sounds/Hero.aiff")
    /// How long the ring lasts, at most.
    public nonisolated static let ringMs = 1_100

    private static let soft = sound(file)
    private static let ring = sound(ringFile)

    private static func sound(_ file: URL) -> SystemSoundID? {
        var id = SystemSoundID()
        return AudioServicesCreateSystemSoundID(file as CFURL, &id) == kAudioServicesNoError ? id : nil
    }

    public static func play() { play(soft) }
    public static func playRing() { play(ring) }

    private static func play(_ id: SystemSoundID?) {
        if let id { AudioServicesPlayAlertSoundWithCompletion(id, nil) }
    }
}
