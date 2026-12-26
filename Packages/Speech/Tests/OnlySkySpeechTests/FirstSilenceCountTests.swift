// What the log counts: whether the text of the first silence stood for the sentence, and why not. Nothing of what was said.
import Testing
@testable import OnlySkySpeech

@Suite("The text of the first silence: why it does not stand for a sentence")
struct FirstSilenceCountTests {
    private func ended(id: Int = 3, after speechFrames: Int = 7, isWhole: Bool = true) -> SpeechSegmenter.Ended {
        SpeechSegmenter.Ended(id: id, segment: nil, speechFrames: speechFrames, isWhole: isWhole)
    }

    private func partial(silentAfter: Int? = 7, doubt: String? = nil) -> VADContinuousListener.LastPartial {
        VADContinuousListener.LastPartial(segmentID: 3, text: "apri la posta", audioMs: 900, silentAfter: silentAfter, doubt: doubt)
    }

    @Test("It stands when it was read in the silence that ended the sentence, and nothing speaks against it")
    func stands() {
        #expect(VADContinuousListener.unread(ended(), lastPartial: partial()) == nil)
    }

    @Test("It does not: a late engine, no text in time, another sentence, a cut")
    func doesNot() {
        #expect(VADContinuousListener.unread(ended(), lastPartial: partial(doubt: "late or failed: apple en")) == "late or failed: apple en")
        #expect(VADContinuousListener.unread(ended(), lastPartial: partial(silentAfter: 6)) == "no text yet")
        #expect(VADContinuousListener.unread(ended(), lastPartial: partial(silentAfter: nil)) == "no text yet")
        #expect(VADContinuousListener.unread(ended(), lastPartial: nil) == "no text yet")
        #expect(VADContinuousListener.unread(ended(id: 4), lastPartial: partial()) == "no text yet")
        #expect(VADContinuousListener.unread(ended(isWhole: false), lastPartial: partial()) == "cut")
    }
}
