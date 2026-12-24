// Real models, opt-in only. Off unless ONLYSKY_SPEECH_E2E=1: the first run downloads several hundred MB
// of Core ML models from Hugging Face into FluidAudio's caches (see each component's documentation).
// No microphone is used: test speech is rendered offline with AVSpeechSynthesizer.write, which plays
// nothing. Only the last test plays audio, and only with ONLYSKY_SPEECH_E2E_AUDIBLE=1 as well.
//
//   ONLYSKY_SPEECH_E2E=1 swift test --filter EndToEnd
import AVFoundation
import Foundation
import OnlySkyContract
import Synchronization
import Testing
@testable import OnlySkySpeech

private let environment = ProcessInfo.processInfo.environment
private let endToEndEnabled = environment["ONLYSKY_SPEECH_E2E"] == "1"
private let audibleEnabled = endToEndEnabled && environment["ONLYSKY_SPEECH_E2E_AUDIBLE"] == "1"

@Suite("EndToEnd: real models (ONLYSKY_SPEECH_E2E=1)", .serialized, .enabled(if: endToEndEnabled))
struct EndToEndTests {
    @Test("Parakeet v3 transcribes Italian speech")
    func parakeetItalian() async throws {
        let audio = try await OfflineSpeech.render("Apri Safari e crea una nuova scheda.", locale: "it-IT")
        let transcriber = ParakeetTranscriber()
        try await transcriber.prepare()
        #expect(transcriber.isPrepared)
        #expect(ParakeetTranscriber.isModelCached)

        let transcript = try await transcriber.transcribe(samples: audio)
        #expect(transcript.isFinal)
        #expect(transcript.text.lowercased().contains("safari"), "heard: \(transcript.text)")

        // The same engine behind RollingTranscriber, fed in 40 ms chunks.
        let rolling = RollingTranscriber(transcriber: transcriber, intervalMs: 250)
        for start in stride(from: 0, to: audio.count, by: 640) {
            rolling.append(Array(audio[start..<min(start + 640, audio.count)]))
        }
        let final = try await rolling.finish()
        #expect(final.text.lowercased().contains("safari"), "heard: \(final.text)")
    }

    @Test("Silero finds speech in speech and not in silence")
    func sileroSpeechAndSilence() async throws {
        let audio = try await OfflineSpeech.render("Ciao, questa è una prova del rilevatore di voce.", locale: "it-IT")
        let vad = SileroVAD()
        try await vad.prepare()

        var speechPeak: Float = 0
        for start in stride(from: 0, to: audio.count, by: 640) {
            let chunk = Array(audio[start..<min(start + 640, audio.count)])
            speechPeak = max(speechPeak, try await vad.speechProbability(chunk))
        }
        await vad.reset()
        var silencePeak: Float = 0
        for _ in 0..<50 {
            silencePeak = max(silencePeak, try await vad.speechProbability([Float](repeating: 0, count: 640)))
        }
        #expect(speechPeak > 0.5, "speech peak \(speechPeak)")
        #expect(silencePeak < 0.5, "silence peak \(silencePeak)")
    }

    @Test("Kokoro synthesizes English that Parakeet understands (nothing is played)")
    func kokoroRoundTrip() async throws {
        let engine = FluidKokoroEngine(voice: KokoroSpeaker.defaultEnglishVoice, speed: 1)
        try await engine.prepare()
        var samples: [Float] = []
        for try await chunk in engine.synthesize("Hello, please open the settings window.") {
            samples += chunk
        }
        #expect(samples.count > Int(engine.sampleRate) / 2)

        let transcriber = ParakeetTranscriber()
        try await transcriber.prepare()
        let audio16k = OfflineSpeech.resample(samples, from: engine.sampleRate, to: 16_000)
        let transcript = try await transcriber.transcribe(samples: audio16k)
        #expect(transcript.text.lowercased().contains("settings"), "heard: \(transcript.text)")
    }

    @Test("KokoroSpeaker speaks aloud (also needs ONLYSKY_SPEECH_E2E_AUDIBLE=1)", .enabled(if: audibleEnabled))
    func audible() async throws {
        let speaker = KokoroSpeaker()
        try await speaker.prepare()
        await speaker.speak("Hello, this is OnlySky speaking with Kokoro.")
        await speaker.speak("Ciao, questa è la voce italiana di sistema.")

        let interrupted = Task { await speaker.speak("This long sentence should be cut off almost immediately.") }
        try await Task.sleep(for: .milliseconds(600))
        speaker.stop()
        #expect(await finishes(interrupted, within: .seconds(1)))
    }
}

/// Renders speech to 16 kHz mono samples without playing it.
enum OfflineSpeech {
    private final class Collector: Sendable {
        let state = Mutex((samples: [Float](), sampleRate: 0.0, done: false))
    }

    static func render(_ text: String, locale: String) async throws -> [Float] {
        let synthesizer = AVSpeechSynthesizer()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: locale)
        let collector = Collector()
        let (samples, sampleRate): ([Float], Double) = await withCheckedContinuation { continuation in
            synthesizer.write(utterance) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer else { return }
                if pcm.frameLength == 0 {
                    let result = collector.state.withLock { state -> ([Float], Double)? in
                        guard !state.done else { return nil }
                        state.done = true
                        return (state.samples, state.sampleRate)
                    }
                    if let result { continuation.resume(returning: result) }
                    return
                }
                let count = Int(pcm.frameLength)
                var chunk = [Float](repeating: 0, count: count)
                if let floats = pcm.floatChannelData?[0] {
                    for index in 0..<count { chunk[index] = floats[index] }
                } else if let ints = pcm.int16ChannelData?[0] {
                    for index in 0..<count { chunk[index] = Float(ints[index]) / Float(Int16.max) }
                }
                let rate = pcm.format.sampleRate
                collector.state.withLock { state in
                    state.samples += chunk
                    state.sampleRate = rate
                }
            }
        }
        _ = synthesizer
        return resample(samples, from: sampleRate, to: 16_000)
    }

    /// Linear-interpolation resampler; good enough for test speech.
    static func resample(_ samples: [Float], from source: Double, to target: Double) -> [Float] {
        guard source > 0, !samples.isEmpty, source != target else { return samples }
        let ratio = source / target
        let count = Int(Double(samples.count) / ratio)
        return (0..<count).map { index in
            let position = Double(index) * ratio
            let lower = Int(position)
            let upper = min(lower + 1, samples.count - 1)
            let fraction = Float(position - Double(lower))
            return samples[lower] * (1 - fraction) + samples[upper] * fraction
        }
    }
}
