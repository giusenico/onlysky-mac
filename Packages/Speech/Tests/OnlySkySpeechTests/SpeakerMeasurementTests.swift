// Measures the real CAM++ model on recordings. Opt-in: skipped unless both variables are set. Downloads nothing,
// plays nothing, records nothing; reads the model from the folder given.
//
//   ONLYSKY_SPEAKER_MODEL=<folder with the two _v2.mlmodelc> ONLYSKY_SPEAKER_CLIPS=<folder> \
//       swift test --filter SpeakerMeasurement
//
// Clips: 16 kHz mono WAV, named `<voice>-<e|s><number>-<condition>.wav`; `e` are the enrolment sentences, `s` the
// others, each as the listener delivers it (0.2 s before the speech, 0.3 s after). The first run writes every
// clip's print to `prints.jsonl` beside the clips' folder; later runs only read that file. For synthetic voices:
// a real person's prints are private, so delete the file at once if the clips are of one.
import AVFoundation
import Foundation
import Testing
@testable import OnlySkySpeech

private let environment = ProcessInfo.processInfo.environment
private let modelFolder = environment["ONLYSKY_SPEAKER_MODEL"].map { URL(fileURLWithPath: $0, isDirectory: true) }
private let clipsFolder = environment["ONLYSKY_SPEAKER_CLIPS"].map { URL(fileURLWithPath: $0, isDirectory: true) }

@Suite("SpeakerMeasurement: the real CAM++ model", .serialized, .enabled(if: modelFolder != nil && clipsFolder != nil))
struct SpeakerMeasurementTests {
    private struct Clip: Codable {
        let voice: String
        /// `e00`… (enrolment) or `s00`…
        let sentence: String
        let condition: String
        let seconds: Double
        let level: Float
        let milliseconds: Double
        let print: Voiceprint
    }

    private var printsFile: URL { clipsFolder!.deletingLastPathComponent().appendingPathComponent("prints.jsonl") }

    private func saved() throws -> [Clip] {
        guard let data = try? Data(contentsOf: printsFile) else { return [] }
        return try data.split(separator: 10).map { try JSONDecoder().decode(Clip.self, from: $0) }
    }

    @Test("every clip's print, once: only those not saved yet are computed")
    func prints() async throws {
        let done = Set(try saved().map { "\($0.voice)-\($0.sentence)-\($0.condition).wav" })
        let files = try FileManager.default.contentsOfDirectory(at: clipsFolder!, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "wav" && !done.contains($0.lastPathComponent) }.sorted { $0.path < $1.path }
        guard !files.isEmpty else { return }
        let clock = ContinuousClock()
        let recognizer = SpeakerRecognizer(engine: FluidCampPlusEngine(folder: modelFolder!))
        let loading = try await clock.measure { try await recognizer.prepare() }
        print("load: \(milliseconds(loading)) ms")
        var lines = (try? Data(contentsOf: printsFile)) ?? Data()
        var skipped = 0
        for file in files {
            let name = file.deletingPathExtension().lastPathComponent.split(separator: "-").map(String.init)
            let samples = try Self.read(file)
            var speech = SpokenAudio(samples: [])
            var voice: Voiceprint?
            let time = try await clock.measure {
                speech = SpokenAudio(SpeechSegment(samples: samples))
                do { voice = try await recognizer.voiceprint(of: speech.samples) } catch SpeakerRecognizerError.tooLittleSpeech {}
            }
            guard let voice, name.count == 3 else { skipped += 1; continue }
            lines += try JSONEncoder().encode(
                Clip(voice: name[0], sentence: name[1], condition: name[2], seconds: speech.seconds, level: speech.level,
                    milliseconds: milliseconds(time), print: voice)) + Data("\n".utf8)
        }
        try lines.write(to: printsFile)
        print("clips: \(files.count), too short for the model: \(skipped), memory now \(Self.residentMegabytes) MB")
    }

    /// Voices so alike that they are nearly one: counted among the strangers, and also by themselves.
    private static let twins: [Set<String>] = [["eddy", "reed"], ["flo", "shelley"]]

    private struct Owner: Codable {
        let voice: String
        let enrolled: String
        /// Learned also in the added places, or only as heard.
        let elsewhere: Bool
        let learned: OwnerVoice
    }

    @Test("the verdicts of the code as it is, each voice as the owner in turn, learned only as heard and elsewhere too")
    func verdicts() async throws {
        let clips = try saved()
        let voices = Set(clips.map(\.voice)).sorted()
        let recognizer = SpeakerRecognizer(engine: FluidCampPlusEngine(folder: modelFolder!))
        try await recognizer.prepare()
        // Constants are fitted on the even sentences: the odd ones say how good they are.
        let heard = clips.filter { $0.sentence.hasPrefix("s") && Int($0.sentence.dropFirst())! % 2 == 1 }
        var owners: [Owner] = []
        var times: [Double] = [], timesAsHeard: [Double] = []
        for enrolled in ["clean", "room"] {
            for voice in voices {
                var asHeard = OwnerVoiceEnrolment(), elsewhere = OwnerVoiceEnrolment()
                for clip in clips where clip.voice == voice && clip.sentence.hasPrefix("e") && clip.condition == enrolled {
                    let file = clipsFolder!.appendingPathComponent("\(voice)-\(clip.sentence)-\(enrolled).wav")
                    let speech = SpokenAudio(SpeechSegment(samples: try Self.read(file)))
                    let start = ContinuousClock.now
                    let sentence = try await recognizer.enrolmentSentence(of: speech)
                    times.append(milliseconds(ContinuousClock.now - start))
                    let startAsHeard = ContinuousClock.now
                    _ = try await recognizer.voiceprint(of: speech.samples)
                    timesAsHeard.append(milliseconds(ContinuousClock.now - startAsHeard))
                    _ = elsewhere.add(sentence)
                    _ = asHeard.add(
                        EnrolmentSentence(
                            asHeard: sentence.asHeard, elsewhere: [], seconds: sentence.seconds, level: sentence.level))
                }
                for (enrolment, places) in [(asHeard, false), (elsewhere, true)] {
                    guard let learned = enrolment.ownerVoice else { continue }
                    owners.append(Owner(voice: voice, enrolled: enrolled, elsewhere: places, learned: learned))
                }
            }
        }
        for (label, times) in [("only as heard", timesAsHeard.sorted()), ("elsewhere too", times.sorted())] {
            print(String(format: "enrolment sentence, \(label): p50 %.1f ms, p90 %.1f ms, max %.1f ms",
                times[times.count / 2], times[times.count * 9 / 10], times.last!))
        }
        try owners.reduce(into: Data()) { $0 += try JSONEncoder().encode($1) + Data("\n".utf8) }
            .write(to: clipsFolder!.deletingLastPathComponent().appendingPathComponent("owners.jsonl"))

        for enrolled in ["clean", "room"] {
            for places in [false, true] {
                let learned = owners.filter { $0.enrolled == enrolled && $0.elsewhere == places }
                let agreements = learned.map(\.learned.agreement)
                print("== enrolled \(enrolled), \(places ? "elsewhere too" : "only as heard"): \(learned.count)/\(voices.count) voices,"
                    + " agreement \(agreements.min() ?? 0)…\(agreements.max() ?? 0)")
                var counts: [String: [Int]] = [:]
                for owner in learned {
                    for clip in heard {
                        let column = switch owner.learned.classify(clip.print, speechSeconds: clip.seconds) {
                        case .owner: 0
                        case .unsure(leansToOwner: true): 1
                        case .unsure(leansToOwner: false): 2
                        case .other: 3
                        }
                        var who = [clip.voice == owner.voice ? "OWNER" : "STRANGER"]
                        if Self.twins.contains([clip.voice, owner.voice]) { who.append("(TWINS)") }
                        let length = clip.seconds < 1 ? "<1" : clip.seconds < 2 ? "1-2" : clip.seconds < 4 ? "2-4" : ">4"
                        for who in who {
                            for key in ["\(clip.condition) \(length)", "\(clip.condition) all", "all all"] {
                                counts["\(who) \(key)", default: [0, 0, 0, 0]][column] += 1
                            }
                        }
                    }
                }
                for (key, count) in counts.sorted(by: { $0.key < $1.key }) {
                    let total = count.reduce(0, +)
                    let shares = count.map { String(format: "%6.2f%%", 100 * Double($0) / Double(total)) }.joined(separator: " ")
                    print("\(key.padding(toLength: 24, withPad: " ", startingAt: 0)) n \(total)\towner/unsure+/unsure-/other \(shares)")
                }
            }
        }
    }

    private static var residentMegabytes: Int {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return Int(info.resident_size) >> 20
    }

    private func milliseconds(_ duration: Duration) -> Double { duration / .milliseconds(1) }

    private static func read(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        try #require(file.processingFormat.sampleRate == 16_000 && file.processingFormat.channelCount == 1)
        let buffer = try #require(
            AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }
}
