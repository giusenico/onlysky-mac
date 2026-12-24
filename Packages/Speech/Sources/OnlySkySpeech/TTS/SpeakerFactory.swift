import OnlySkyContract

/// Builds the app's voice.
public struct SpeakerFactory {
    /// A `KokoroSpeaker`: Kokoro for English, the system `it-IT` voice for Italian. Loads nothing: until
    /// `(speaker as? SpeechPreparing)?.prepare()` completes, every utterance uses the system voice.
    public static func makeDefault() -> SpeechSynthesizing {
        KokoroSpeaker()
    }
}
