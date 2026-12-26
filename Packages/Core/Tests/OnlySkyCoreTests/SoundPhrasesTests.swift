// The volume and what plays, by voice: in both languages, what each does, and what people say to each other about the same things.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let grammar = InstantGrammar()

@Suite("The Mac's sound")
struct SoundPhrasesTests {
    static let volume: [(String, SoundKey)] = [
        ("Alza il volume", .changeVolume(12)), ("Abbassa il volume", .changeVolume(-12)), ("Alza un po' il volume", .changeVolume(6)), ("Abbassa di poco l'audio", .changeVolume(-6)), ("Abbassa molto il volume", .changeVolume(-30)),
        ("Volume al 30", .setVolume(30)), ("Volume al 30%", .setVolume(30)), ("Metti il volume al trenta per cento", .setVolume(30)), ("Metti il volume a 5", .setVolume(5)), ("Volume 50", .setVolume(50)), ("Porta il volume a metà", .setVolume(50)),
        ("Volume al massimo", .setVolume(100)), ("Alza il volume al massimo", .setVolume(100)), ("Alza il volume di 20", .changeVolume(20)), ("Abbassa il volume del 10%", .changeVolume(-10)), ("Volume su", .changeVolume(12)), ("Volume più basso", .changeVolume(-12)),
        ("Più volume", .changeVolume(12)), ("Abbassa la musica", .changeVolume(-12)), ("Metti la musica più forte", .changeVolume(12)), ("Mi alzi il volume?", .changeVolume(12)), ("Puoi abbassare il volume?", .changeVolume(-12)),
        ("Turn up the volume", .changeVolume(12)), ("Turn the volume down", .changeVolume(-12)), ("Turn it up a bit", .changeVolume(6)), ("Turn it down", .changeVolume(-12)), ("Volume up", .changeVolume(12)), ("Louder", .changeVolume(12)), ("Make it quieter", .changeVolume(-12)),
        ("Set the volume to 30", .setVolume(30)), ("Set the volume to thirty percent", .setVolume(30)), ("Volume to 40%", .setVolume(40)), ("Turn the volume all the way up", .setVolume(100)), ("Lower the volume by 20", .changeVolume(-20)),
        ("Could you turn the music down a little?", .changeVolume(-6)), ("Raise the volume", .changeVolume(12)), ("Full volume", .setVolume(100)),
        ("Più forte", .changeVolume(12)), ("un po' più forte", .changeVolume(6)), ("Meno forte", .changeVolume(-12)), ("Metti su il volume", .changeVolume(12)), ("Tira giù il volume", .changeVolume(-12)),
    ]
    static let playing: [(String, SoundKey)] = [
        ("Muto", .mute), ("Togli l'audio", .mute), ("Silenzia il Mac", .mute), ("Togli il muto", .unmute), ("Riattiva l'audio", .unmute), ("Pausa", .pause), ("Metti in pausa", .pause), ("Metti in pausa la musica", .pause), ("Pausa la musica", .pause),
        ("Ferma la musica", .pause), ("Metti in pausa il video", .pause), ("Puoi mettere in pausa la musica?", .pause), ("Riprendi la musica", .play), ("Fai ripartire la musica", .play), ("Prossima canzone", .nextTrack), ("Salta questa canzone", .nextTrack),
        ("Passa al brano successivo", .nextTrack), ("Canzone precedente", .previousTrack), ("Torna alla canzone di prima", .previousTrack),
        ("Mute", .mute), ("Mute the sound", .mute), ("Unmute", .unmute), ("Turn the sound back on", .unmute), ("Pause", .pause), ("Pause the music", .pause), ("Stop the music", .pause), ("Can you pause the video?", .pause), ("Resume the music", .play),
        ("Next song", .nextTrack), ("Skip this song", .nextTrack), ("Go to the next track", .nextTrack), ("Previous song", .previousTrack), ("Go back to the previous track", .previousTrack),
        ("Metti su la musica", .play), ("Metti su un po' di musica", .play), ("Accendi la musica", .play), ("Fai partire la musica", .play), ("Puoi mettere su la musica?", .play), ("Put some music on", .play), ("Put on some music", .play), ("Turn on the music", .play),
    ]

    @Test("understood; whom it is for is still to be checked", arguments: volume + playing)
    func understood(_ utterance: String, _ key: SoundKey) {
        #expect(grammar.match(utterance) == [key.action])
        #expect(!grammar.isPlainCommand(utterance))
        #expect(OpenMicFilter().judge(utterance, context: OpenMicContext(inConversation: true, ownerSpeaking: true)) == .command)
        // «Puoi…» is asked of OnlySky, whatever it asks.
        let isAsked = ["Puoi ", "Mi ", "Can ", "Could "].contains(where: utterance.hasPrefix)
        #expect(OpenMicFilter().judge(utterance, context: OpenMicContext()) == (isAsked ? .command : .likelyCommand))
        #expect(!grammar.isStop(utterance, whileRunning: true))
        #expect(!OpenMicFilter().isPauseRequest(utterance) || ["Pausa", "Metti in pausa", "Pause"].contains(utterance))
    }

    @Test("said to somebody, or about something else", arguments: [
        "Abbassa la voce", "Abbassa la testa", "Alza la mano", "Alza la tapparella", "Il volume è troppo alto", "Il volume 3 dell'enciclopedia", "Volume 2", "Che volume", "Il volume", "Abbassa la tv", "Metti la musica", "Metti una canzone di Vasco",
        "Bella musica", "Quella canzone è triste", "È muto", "Sei muto?", "Facciamo una pausa", "Pausa caffè", "Pausa pranzo alle due", "Prossima volta", "La prossima settimana", "Salta la corda", "Salta il pranzo", "Alza il volume al 300", "Volume al 101",
        "Metti su un po' di jazz", "Metti su la musica di Vasco", "Metti su una canzone", "Put some jazz on", "Put on some music by Queen", "Premi più forte", "Parla più forte", "Più piano", "Vai più piano", "Stop", "Ferma", "Continua", "Riprendi", "Mettimi in muto", "Alza e abbassa il volume",
        "Turn down the offer", "Turn it off", "Turn it over", "Turn up on time", "Lower your voice", "The volume is too high", "Play some music", "What a song", "He's mute", "Next time", "Skip lunch", "Pause for a second and think", "Mute me", "Resume", "Skip",
        "The next song is my favourite", "Make it better", "Volume one of the series",
    ])
    func other(_ utterance: String) {
        let action = grammar.match(utterance)
        #expect(action?.contains { SoundKey($0) != nil } != true)
    }

    @Test("each key is written and read back, and is nothing a keyboard has", arguments: (volume + playing).map(\.1))
    func written(_ key: SoundKey) throws {
        #expect(SoundKey(key.action) == key)
        guard case .key(let chord) = key.action else { return }
        #expect(throws: (any Error).self) { try ActionParser.parse("key \(chord.key)") }
    }

    @Test("not a sound key", arguments: ["volume=101", "volume=-1", "volume=", "volume+", "volume+900", "volume", "pause", "play", "m"])
    func unread(_ name: String) {
        #expect(SoundKey(.key(chord([], name))) == nil)
        #expect(SoundKey(.key(chord([.cmd], "mute"))) == nil)
        #expect(SoundKey(.scroll(.down, amount: 3)) == nil && SoundKey(nil) == nil)
    }

    @Test("«pausa» alone, during a task, is for the task")
    func pause() {
        for utterance in ["Pausa", "Metti in pausa", "Pause"] { #expect(OpenMicFilter().isPauseRequest(utterance)) }
        for utterance in ["Metti in pausa la musica", "Pausa la musica", "Pause the music"] { #expect(!OpenMicFilter().isPauseRequest(utterance)) }
    }

    @Test("louder and the next song can be asked again; a pause would start it")
    func again() {
        for key in [SoundKey.changeVolume(12), .changeVolume(-6), .nextTrack, .previousTrack] { #expect(RepeatPhrases.actions("ancora", after: [key.action]) == [key.action]) }
        for key in [SoundKey.pause, .play, .mute, .unmute, .setVolume(30)] { #expect(RepeatPhrases.actions("ancora", after: [key.action]) == nil) }
    }

    @Test("the gate: for the Mac, not for the app in front, even with a password field or an excluded app there", arguments: [SafetyProfile.relaxed, .strict])
    func gate(_ profile: SafetyProfile) async {
        let gate = SafetyGate(policy: SafetyPolicy(excludedBundleIDs: ["com.example.vault"], profile: profile))
        let password = element(1, "Password", role: "AXTextField", focused: true, secure: true)
        for key in (Self.volume + Self.playing).map(\.1) {
            for app in ["com.example.vault", "com.apple.Terminal", "com.apple.systempreferences", "com.apple.TextEdit"] {
                #expect(await gate.decide(key.action, target: password, context: GateContext(utterance: "", appName: "App", bundleID: app)) == .allow)
            }
        }
    }
}
