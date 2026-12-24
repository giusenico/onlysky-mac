import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkySpeech

/// What this package says to a person, in both languages. The Italian is checked word for word where each text belongs.
@Suite("Texts in both languages")
struct SpokenTextsTests {
    private static let texts: [@Sendable () -> String] = [
        { VADContinuousListener.modelDownloadDescription }, { SpeakerRecognizer.modelDownloadDescription },
        { ContinuousListeningError.modelNotDownloaded.localizedDescription }, { ContinuousListeningError.modelNotReady.localizedDescription },
        { VoiceprintStoreError.cannotWrite.localizedDescription }, { VoiceprintStoreError.cannotDelete.localizedDescription },
        { SpeakerRecognizerError.modelNotDownloaded.localizedDescription }, { SpeakerRecognizerError.tooLittleSpeech.localizedDescription },
        { SpeakerRecognizerError.noVoiceFound.localizedDescription },
        { OwnerVoiceEnrolment.Refusal.tooShort.localizedDescription }, { OwnerVoiceEnrolment.Refusal.tooQuiet.localizedDescription },
        { OwnerVoiceEnrolment.Refusal.unlikeTheOthers.localizedDescription },
    ]

    @Test("Each follows the language in force, also when it changes")
    func bothLanguages() {
        for text in Self.texts {
            let italian = AppLanguage.$forced.withValue(.italian) { text() }
            let english = AppLanguage.$forced.withValue(.english) { text() }
            #expect(SpeechLanguage.detect(italian) == .italian, "\(italian)")
            #expect(SpeechLanguage.detect(english) == .english, "\(english)")
            #expect(AppLanguage.$forced.withValue(.italian) { text() } == italian)
        }
    }

    @Test("The download prompts name the size and the source in English too")
    func downloads() {
        AppLanguage.$forced.withValue(.english) {
            #expect(VADContinuousListener.modelDownloadDescription.contains("about 1 MB from Hugging Face (FluidInference/silero-vad-coreml)"))
            #expect(SpeakerRecognizer.modelDownloadDescription.contains("about 29 MB from Hugging Face (FluidInference/campplus-coreml)"))
        }
    }
}
