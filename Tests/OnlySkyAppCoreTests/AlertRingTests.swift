// The sound of a timer (`AlertSound.ringFile`) as the microphone would hear it: none of the sounds that an alert may wait for. The session mutes the
// microphone for it all the same (`RingTests`).
import AVFoundation
import Foundation
import Testing
@testable import OnlySkyAppCore
@testable import OnlySkySpeech

@Suite("The sound that rings")
struct AlertRingTests {
    private func samples(at rate: Double) throws -> [Float] {
        let file = try AVAudioFile(forReading: AlertSound.ringFile)
        let input = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: input)
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let converter = try #require(AVAudioConverter(from: file.processingFormat, to: format))
        let output = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(file.length) * rate / file.processingFormat.sampleRate) + 1_024))
        var isRead = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            status.pointee = isRead ? .endOfStream : .haveData
            defer { isRead = true }
            return isRead ? nil : input
        }
        return Array(UnsafeBufferPointer(start: try #require(output.floatChannelData)[0], count: Int(output.frameLength)))
    }

    @Test("It lasts no longer than the microphone is muted for it")
    func length() throws {
        let file = try AVAudioFile(forReading: AlertSound.ringFile)
        #expect(Double(file.length) / file.processingFormat.sampleRate * 1_000 <= Double(AlertSound.ringMs))
    }

    @Test("Heard loud or soft, no look of the Mac's classifier takes it for a doorbell, a phone, an alarm clock, a beep or anything else that can be waited for", arguments: [Float(1), 0.3, 0.05])
    func isNoneOfThem(_ volume: Float) throws {
        final class Looks { var all: [(window: SoundTarget.Window, confidences: [String: Double])] = [] }
        let looks = Looks()
        let classifier = try AppleSoundClassifier(windows: SoundTarget.Window.allCases) { window, confidences, _ in looks.all.append((window, confidences)) }
        let silence = [Float](repeating: 0, count: 16_000)
        let audio = silence + (try samples(at: 16_000).map { $0 * volume }) + silence + silence
        for start in stride(from: 0, to: audio.count, by: 640) { classifier.analyze(Array(audio[start..<min(start + 640, audio.count)])) }
        #expect(Set(looks.all.map(\.window)) == Set(SoundTarget.Window.allCases))
        for look in looks.all {
            for target in SoundTarget.all where target.window == look.window {
                #expect(target.classes.allSatisfy { look.confidences[$0, default: 0] < target.confidence }, "\(target.name)")
            }
        }
    }
}
