import Foundation
import Testing
@testable import OnlySkySpeech

@Suite("Voiceprint")
struct VoiceprintTests {
    @Test("similarity is 1 for the same voice whatever the scale, 0 for unrelated ones, −1 for opposite ones")
    func similarity() throws {
        let one = try #require(Voiceprint([3, 0, 4]))
        #expect(abs(one.similarity(to: try #require(Voiceprint([6, 0, 8]))) - 1) < 1e-6)
        #expect(abs(one.similarity(to: try #require(Voiceprint([0, 2, 0])))) < 1e-6)
        #expect(abs(one.similarity(to: try #require(Voiceprint([-3, 0, -4]))) + 1) < 1e-6)
    }

    @Test("numbers that are no voice are refused: none, all zero, NaN, infinite")
    func refusesUnusableNumbers() {
        #expect(Voiceprint([]) == nil)
        #expect(Voiceprint([0, 0, 0]) == nil)
        #expect(Voiceprint([1, .nan]) == nil)
        #expect(Voiceprint([1, .infinity]) == nil)
        #expect(Voiceprint([.greatestFiniteMagnitude, .greatestFiniteMagnitude]) == nil)
    }

    @Test("prints of different sizes (another model) cannot be compared: 0, and never a crash")
    func differentSizes() throws {
        #expect(try #require(Voiceprint([1, 0])).similarity(to: try #require(Voiceprint([1, 0, 0]))) == 0)
    }

    @Test("encoding and decoding keeps the print")
    func roundTrip() throws {
        let print = FakeVoices.print(voice: 2, likeness: 0.7, variant: 3)
        let decoded = try JSONDecoder().decode(Voiceprint.self, from: JSONEncoder().encode(print))
        #expect(decoded == print)
    }

    @Test("a damaged encoded print fails to decode, with an error that shows none of it")
    func damaged() throws {
        // Not base64; not a whole number of floats; a NaN; nothing.
        let nan = Data([0, 0, 0xC0, 0x7F]).base64EncodedString()
        for text in ["\"0.12345,0.54321\"", "\"AAAA\"", "\"\(nan)\"", "\"\"", "[0.12345, 0.54321]"] {
            do {
                _ = try JSONDecoder().decode(Voiceprint.self, from: Data(text.utf8))
                Issue.record("decoded \(text)")
            } catch {
                for shown in [String(describing: error), String(reflecting: error), error.localizedDescription] {
                    #expect(!shown.contains("12345") && !shown.contains("54321") && !shown.contains(nan))
                }
            }
        }
    }

    @Test("no way of printing a print, or anything that holds one, shows its numbers")
    func neverPrinted() throws {
        let print = try #require(Voiceprint([0.6, 0.8]))
        let owner = FakeVoices.owner(likeness: 0.9)
        var enrolment = OwnerVoiceEnrolment()
        let sentence = EnrolmentSentence(asHeard: print, elsewhere: [print], seconds: 3, level: -23)
        _ = enrolment.add(sentence)
        func everyWay(_ value: Any) -> String {
            var dumped = ""
            dump(value, to: &dumped)
            return ["\(value)", String(describing: value), String(reflecting: value), "\(Optional(value) as Any)",
                "\([value])", "\((1, value))", dumped].joined(separator: "\n")
        }
        for text in [everyWay(print), everyWay(owner), everyWay(enrolment), everyWay(sentence), everyWay(["k": print])] {
            #expect(!text.contains("0.6") && !text.contains("0.8") && !text.contains("0.9"), "\(text)")
            #expect(!text.contains("numbers"), "\(text)")
        }
        #expect("\(print)" == "Voiceprint(private)")
    }

    @Test("the mean print is like each of its prints, and has unit length")
    func mean() throws {
        let prints = (0..<4).map { FakeVoices.print(voice: 1, likeness: 0.8, variant: $0) }
        let mean = try #require(Voiceprint.mean(of: prints))
        // cos(x, mean of 4) = (1 + 3 × 0.64) / (4 × |mean|), |mean|² = (4 + 12 × 0.64) / 16
        for print in prints { #expect(abs(mean.similarity(to: print) - 0.8544) < 1e-3) }
        #expect(abs(mean.similarity(to: mean) - 1) < 1e-5)
        #expect(Voiceprint.mean(of: []) == nil)
    }
}
