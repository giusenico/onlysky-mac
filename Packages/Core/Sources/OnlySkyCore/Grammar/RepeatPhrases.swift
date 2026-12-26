// OnlySkyCore — «ancora», «di più», «altre due volte», "again", "a bit more": the last step once more.
//
// Said to people all day long: the session takes them only right after a step of its own (`Session+Repeat`).
import OnlySkyContract

public enum RepeatPhrases {
    /// What `utterance` makes of `steps`, just done; nil when it asks for something else, or doing them again may cost something.
    public static func actions(_ utterance: String, after steps: [Action]) -> [Action]? {
        guard let times = times(utterance) ?? scrollsOn(utterance, steps), !steps.isEmpty, steps.allSatisfy(isHarmless) else { return nil }
        // «Premi giù tre volte», «altre due volte»: two, not six.
        let unit = times.isCounted && steps.allSatisfy({ $0 == steps[0] }) ? [steps[0]] : steps
        return Array(repeating: unit, count: max(1, min(times.count, maxActions / unit.count))).flatMap { $0 }
    }

    /// Scrolls, and the keys that move, zoom, undo or correct: never one that sends, closes, pastes or presses a button. Where ⌫ would delete
    /// more than a letter the gate asks, as the first time.
    public static func isHarmless(_ action: Action) -> Bool {
        switch action {
        case .scroll(_, _, let modifiers): return modifiers.isEmpty
        case .key(let chord):
            switch SoundKey(action) {
            case .changeVolume, .nextTrack, .previousTrack: return true
            case .setVolume, .mute, .unmute, .play, .pause, nil: break
            }
            return keys[chord.key].map { $0.contains(chord.modifiers) } ?? false
        default: return false
        }
    }

    /// The sound and the brightness of the screen: the same whatever app is in front.
    public static func isOfTheMac(_ action: Action) -> Bool {
        if SoundKey(action) != nil { return true }
        guard case .key(let chord) = action else { return false }
        return chord.modifiers.isEmpty && brightness.contains(chord.key)
    }

    // MARK: - Words

    struct Times { let count: Int, isCounted: Bool }

    static func times(_ utterance: String) -> Times? {
        let words = BoardPhrases.withoutCourtesy(TextNormalizer.words(utterance))
        let phrase = words.joined(separator: " ")
        if once.contains(phrase) { return Times(count: 1, isCounted: false) }
        var rest = words[...]
        if let lead = leads.first(where: { rest.starts(with: $0) }) { rest = rest.dropFirst(lead.count) }
        if let count = wholeCounts[rest.joined(separator: " ")] { return Times(count: count, isCounted: true) }
        // «Altre due volte», «ancora tre», "three more times", "two times more".
        let isMore = rest.contains(where: more.contains)
        guard isMore || rest.count < words.count, rest.last.map(countNouns.contains) == true || isMore else { return nil }
        let number = rest.filter { !more.contains($0) && !countNouns.contains($0) && $0 != "per" }
        guard rest.count - number.count <= 4, let count = KeyPhrases.number(number[...]), count > 0 else { return nil }
        return Times(count: count, isCounted: true)
    }

    /// «Scorri ancora» after «scorri su» goes up.
    private static func scrollsOn(_ utterance: String, _ steps: [Action]) -> Times? {
        guard steps.allSatisfy({ if case .scroll = $0 { true } else { false } }) else { return nil }
        return scrolling.contains(BoardPhrases.withoutCourtesy(TextNormalizer.words(utterance)).joined(separator: " ")) ? Times(count: 1, isCounted: false) : nil
    }

    private static let maxActions = KeyPhrases.maxCount
    private static let scrolling: Set<String> = [
        "scorri ancora", "scorri ancora un po", "scorri un altro po", "scorri di nuovo", "scroll more", "scroll some more", "scroll a bit more", "scroll a little more", "scroll again", "scroll once more",
    ]
    private static let more: Set<String> = ["ancora", "altre", "altri", "more", "again"]
    private static let countNouns: Set<String> = ["volte", "volta", "times", "time"]
    private static let leads = OpenMicTables.longestFirst(["fallo", "rifallo", "ripetilo", "ripeti", "do it", "do that", "repeat it", "repeat that", "repeat"])
    private static let wholeCounts = ["ancora due": 2, "twice more": 2, "another couple of times": 2, "couple more times": 2, "few more times": 3, "un altro paio di volte": 2, "ancora un paio di volte": 2]
    private static let once = BoardPhrases.withoutArticle([
        "ancora", "e ancora", "ancora una volta", "un altra volta", "di nuovo", "ancora un po", "ancora un pochino", "ancora un poco", "un altro po", "un altro pochino", "un po di piu", "un pochino di piu", "un po piu", "di piu", "ancora di piu",
        "molto di piu", "rifallo", "ripeti", "ripetilo", "fallo ancora", "fallo di nuovo", "fallo un altra volta", "fallo ancora una volta",
        "again", "and again", "once again", "once more", "one more time", "one more", "another time", "more", "a bit more", "a little more", "a little bit more", "some more", "even more", "much more", "do it again", "do that again", "do it once more",
        "do it one more time", "repeat", "repeat it", "repeat that", "same again",
    ])

    // MARK: - Keys

    private static let moving: Set<Set<Modifier>> = [[], [.alt], [.shift], [.alt, .shift], [.ctrl]]
    private static let command: Set<Set<Modifier>> = [[.cmd]]
    private static let keys: [String: Set<Set<Modifier>>] = [
        "left": moving, "right": moving, "up": moving, "down": moving, "pageup": [[]], "pagedown": [[]], "tab": [[], [.shift], [.ctrl], [.ctrl, .shift]], "delete": [[], [.alt]], "forwarddelete": [[], [.alt]],
        "z": [[.cmd], [.cmd, .shift]], "+": command, "=": command, "-": command, "[": [[.cmd], [.cmd, .shift]], "]": [[.cmd], [.cmd, .shift]], "g": [[.cmd], [.cmd, .shift]],
        "f14": [[]], "f15": [[]],
    ]
    /// As the grammar asks for it.
    private static let brightness: Set<String> = ["f14", "f15"]
}
