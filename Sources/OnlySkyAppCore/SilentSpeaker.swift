// OnlySkyAppCore — the speaker used when voice replies are off: says nothing, returns at once.
import OnlySkyContract

public struct SilentSpeaker: SpeechSynthesizing {
    public init() {}

    public func speak(_ text: String) async {}

    public func stop() {}
}
