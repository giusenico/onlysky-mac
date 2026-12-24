// Pictures of «La tua voce» and of the learning window, light and dark, drawn off screen from fakes. Opt-in like the others:
// `ONLYSKY_UI_PREVIEWS=<folder> swift test --filter UIPreview`.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import SwiftUI
import Testing
@testable import OnlySkyAppCore

@Suite("UIPreview: the owner's voice", .enabled(if: PreviewOutput.folder != nil), .inEachLanguage)
@MainActor
struct UIPreviewVoice {
    private func voice(_ state: OwnerVoiceState) -> OwnerVoiceModel {
        let session = FakeOwnerVoice(state)
        let model = OwnerVoiceModel(
            store: InMemoryPreferences(),
            downloadDescription: tr("Modello per riconoscere chi parla (CAM++): circa 29 MB da Hugging Face (FluidInference/campplus-coreml), scaricato una sola volta e poi caricato dal disco.", "Model that tells who is speaking (CAM++): about 29 MB from Hugging Face (FluidInference/campplus-coreml), downloaded once and then loaded from disk.")
        ) { session }
        model.refresh()
        return model
    }

    @Test("The «Voce» tab, whole: no recogniser, no voice, voice learned")
    func tab() throws {
        let settings = SettingsModel(store: InMemoryPreferences())
        let listening = ContinuousListeningModel(
            store: InMemoryPreferences(), preparer: PreviewListeningModel(), scheduler: ManualScheduler(), session: { nil }
        )
        let size = CGSize(width: SettingsTexts.windowWidth, height: 800)
        for (name, state) in [
            ("senza-riconoscitore", OwnerVoiceState()), ("senza-voce", OwnerVoiceState(isModelOnDisk: true)),
            ("imparata", OwnerVoiceState(isModelOnDisk: true, isVoiceLearned: true, onlyOwner: true)),
        ] {
            let view = VoiceSettingsTab(language: .preview(), settings: settings, continuousListening: listening, voice: voice(state), learn: {}, forget: {})
                .frame(width: size.width, height: size.height)
                .background(SkyColor.window)
                .tint(SkyColor.control)
            for dark in [false, true] {
                try OffscreenRenderer.render(view, name: "voce-\(name)-\(dark ? "dark" : "light")", dark: dark, size: size)
            }
        }
    }

    @Test("The learning window: reading, refused, done")
    func learning() async throws {
        let owner = voice(OwnerVoiceState(isModelOnDisk: true, isVoiceLearned: true))
        for (name, events) in [
            ("lettura", [VoiceEnrolmentEvent.ready, .accepted(1, of: 5)]),
            ("rifiutata", [.ready, .accepted(1, of: 5), .refused(tr("Ti sento poco: avvicinati al microfono o parla più forte.", "I can barely hear you: move closer to the microphone or speak up."))]),
            ("fatto", [.ready, .learned]),
        ] {
            let session = FakeOwnerVoice()
            let model = VoiceEnrolmentModel { session }
            model.begin()
            #expect(await eventually(timeout: 60) { session.enrolment != nil })
            events.forEach { session.enrolment?.yield($0) }
            #expect(await eventually(timeout: 60) { events.count == 3 ? model.note != nil : model.phase == .learned || model.progress == tr("Frase 2 di 5", "Sentence 2 of 5") })
            for dark in [false, true] {
                let view = VoiceLearningView(model: model, voice: owner, animates: false) {}
                try OffscreenRenderer.render(view, name: "impara-\(name)-\(dark ? "dark" : "light")", dark: dark)
            }
            model.end()
        }
    }
}
