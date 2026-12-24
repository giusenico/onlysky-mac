import Testing
@testable import OnlySkySpeech

@Suite("PauseDetector")
struct PauseDetectorTests {
    @Test("silence without any speech never fires")
    func silenceWithoutSpeechNeverFires() {
        var detector = PauseDetector()
        let fired = (0..<20).map { _ in detector.feed(isSpeech: false, chunkMs: 40) }
        #expect(!fired.contains(true))
    }

    @Test("fires once when non-speech after speech reaches 250 ms, then stays quiet")
    func firesOnceAfterHangover() {
        var detector = PauseDetector()
        #expect(detector.feed(isSpeech: true, chunkMs: 40) == false)
        // 40 ms chunks: 240 ms after six chunks (not yet), 280 ms after seven (fires).
        let fired = (0..<10).map { _ in detector.feed(isSpeech: false, chunkMs: 40) }
        #expect(fired == [false, false, false, false, false, false, true, false, false, false])
    }

    @Test("the default hangover is exactly 250 ms")
    func defaultHangoverIs250ms() {
        var detector = PauseDetector()
        _ = detector.feed(isSpeech: true, chunkMs: 40)
        #expect(detector.feed(isSpeech: false, chunkMs: 249) == false)
        #expect(detector.feed(isSpeech: false, chunkMs: 1) == true)
    }

    @Test("a single chunk as long as the hangover fires")
    func singleLongChunkFires() {
        var detector = PauseDetector(hangoverMs: 250)
        _ = detector.feed(isSpeech: true, chunkMs: 40)
        #expect(detector.feed(isSpeech: false, chunkMs: 250) == true)
    }

    @Test("re-arms after speech resumes")
    func rearmsAfterSpeech() {
        var detector = PauseDetector()
        _ = detector.feed(isSpeech: true, chunkMs: 40)
        #expect(detector.feed(isSpeech: false, chunkMs: 300) == true)
        #expect(detector.feed(isSpeech: false, chunkMs: 300) == false)
        _ = detector.feed(isSpeech: true, chunkMs: 40)
        let fired = (0..<7).map { _ in detector.feed(isSpeech: false, chunkMs: 40) }
        #expect(fired == [false, false, false, false, false, false, true])
    }

    @Test("speech resets accumulated silence")
    func speechResetsSilence() {
        var detector = PauseDetector()
        _ = detector.feed(isSpeech: true, chunkMs: 40)
        let first = (0..<5).map { _ in detector.feed(isSpeech: false, chunkMs: 40) }  // 200 ms
        _ = detector.feed(isSpeech: true, chunkMs: 40)
        let second = (0..<5).map { _ in detector.feed(isSpeech: false, chunkMs: 40) }  // 200 ms again, not 400
        #expect(!first.contains(true))
        #expect(!second.contains(true))
        #expect(detector.feed(isSpeech: false, chunkMs: 40) == false)  // 240 ms
        #expect(detector.feed(isSpeech: false, chunkMs: 40) == true)  // 280 ms
    }

    @Test("custom hangover")
    func customHangover() {
        var detector = PauseDetector(hangoverMs: 100)
        _ = detector.feed(isSpeech: true, chunkMs: 40)
        #expect(detector.feed(isSpeech: false, chunkMs: 40) == false)
        #expect(detector.feed(isSpeech: false, chunkMs: 40) == false)
        #expect(detector.feed(isSpeech: false, chunkMs: 40) == true)
    }
}
