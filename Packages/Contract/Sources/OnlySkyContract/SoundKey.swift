// OnlySkyContract — the Mac's sound as keys (`key volume+12`, `key mute`, `key pausemedia`), as a keyboard has them.
//
// They are for the Mac, whatever app is in front and whatever has the focus: nothing is typed anywhere, nothing is lost, and each is undone by
// saying the contrary.

public enum SoundKey: Hashable, Sendable {
    /// By that many hundredths of the whole.
    case changeVolume(Int)
    /// 0...100.
    case setVolume(Int)
    case mute, unmute
    /// Of whatever plays, or played last: a song, a video, a podcast.
    case play, pause, nextTrack, previousTrack

    public init?(_ action: Action?) {
        guard case .key(let chord)? = action, chord.modifiers.isEmpty else { return nil }
        switch chord.key {
        case "mute": self = .mute
        case "unmute": self = .unmute
        case "playmedia": self = .play
        case "pausemedia": self = .pause
        case "nexttrack": self = .nextTrack
        case "previoustrack": self = .previousTrack
        case let name where name.hasPrefix("volume="):
            guard let percent = Int(name.dropFirst(7)), 0...100 ~= percent else { return nil }
            self = .setVolume(percent)
        case let name where name.hasPrefix("volume+") || name.hasPrefix("volume-"):
            guard let points = Int(name.dropFirst(6)), -100...100 ~= points else { return nil }
            self = .changeVolume(points)
        default: return nil
        }
    }

    public var action: Action {
        let name = switch self {
        case .changeVolume(let points): "volume\(points < 0 ? "" : "+")\(points)"
        case .setVolume(let percent): "volume=\(percent)"
        case .mute: "mute"
        case .unmute: "unmute"
        case .play: "playmedia"
        case .pause: "pausemedia"
        case .nextTrack: "nexttrack"
        case .previousTrack: "previoustrack"
        }
        return .key(KeyChord(modifiers: [], key: name))
    }

    /// What it does, as OnlySky says it of itself.
    public var doing: String {
        switch self {
        case .changeVolume(let points): points < 0 ? tr("Abbasso il volume", "Turning the volume down") : tr("Alzo il volume", "Turning the volume up")
        case .setVolume(let percent): tr("Metto il volume al \(percent)%", "Setting the volume to \(percent)%")
        case .mute: tr("Tolgo l'audio", "Muting the sound")
        case .unmute: tr("Rimetto l'audio", "Turning the sound back on")
        case .play: tr("Riprendo la riproduzione", "Resuming playback")
        case .pause: tr("Metto in pausa la riproduzione", "Pausing playback")
        case .nextTrack: tr("Passo al prossimo brano", "Skipping to the next track")
        case .previousTrack: tr("Torno al brano precedente", "Going back to the previous track")
        }
    }

    /// The same as something to do.
    public var toDo: String {
        switch self {
        case .changeVolume(let points): points < 0 ? tr("abbassare il volume", "turn the volume down") : tr("alzare il volume", "turn the volume up")
        case .setVolume(let percent): tr("mettere il volume al \(percent)%", "set the volume to \(percent)%")
        case .mute: tr("togliere l'audio", "mute the sound")
        case .unmute: tr("rimettere l'audio", "turn the sound back on")
        case .play: tr("riprendere la riproduzione", "resume playback")
        case .pause: tr("mettere in pausa la riproduzione", "pause playback")
        case .nextTrack: tr("passare al prossimo brano", "skip to the next track")
        case .previousTrack: tr("tornare al brano precedente", "go back to the previous track")
        }
    }
}
