// OnlySkyAppCore — Impostazioni › Voce: how OnlySky listens and answers (`VoiceSettingsSection`), then «La tua voce»: the
// recogniser to download (only from its button), the voice to learn, «Ascolta solo me», «Dimentica la mia voce». Every control
// that opens the microphone, downloads, or changes who may command is guarded (`UserInput`).
import OnlySkyKit
import SwiftUI

public struct VoiceSettingsTab: View {
    @ObservedObject var language: LanguageModel
    @ObservedObject var settings: SettingsModel
    @ObservedObject var continuousListening: ContinuousListeningModel
    @ObservedObject var voice: OwnerVoiceModel
    /// Opens the learning window.
    let learn: () -> Void
    /// Asks, then forgets.
    let forget: () -> Void

    public var body: some View {
        Form {
            VoiceSettingsSection(language: language, settings: settings, continuousListening: continuousListening)
            OwnerVoiceSection(voice: voice, learn: learn, forget: forget)
        }
        .skyForm()
    }
}

struct OwnerVoiceSection: View {
    @ObservedObject var voice: OwnerVoiceModel
    let learn: () -> Void
    let forget: () -> Void

    var body: some View {
        Section {
            SettingsCaption(OwnerVoiceTexts.purpose)
            if !voice.state.isModelOnDisk { downloadRow }
            if voice.state.isModelOnDisk { learnRow }
            Toggle(
                isOn: UserInput.guarded(
                    .guarded, "settings only owner", get: { voice.state.onlyOwner }, set: { voice.setOnlyOwner($0) }
                )
            ) {
                Text(OwnerVoiceTexts.onlyOwner)
                Text(OwnerVoiceTexts.onlyOwnerCaption(available: voice.canSwitchOnlyOwner))
            }
            .disabled(!voice.canSwitchOnlyOwner)
            if voice.state.isVoiceLearned {
                HStack {
                    if let problem = voice.problem { errorLine(problem) }
                    Spacer()
                    Button(OwnerVoiceTexts.forget) {
                        if UserInput.allows(.guarded, "settings forget voice") { forget() }
                    }
                }
            }
            SettingsCaption(OwnerVoiceTexts.convenience)
        } header: {
            SettingsHeader(OwnerVoiceTexts.section, symbol: "person.wave.2.fill")
        }
    }

    @ViewBuilder
    private var downloadRow: some View {
        if case .running(let percent) = voice.download {
            HStack(spacing: SkySpace.m) {
                ProgressView(value: Double(percent), total: 100) { Text(OwnerVoiceTexts.downloading(percent: percent)) }
                    .progressViewStyle(.linear)
                Button(OwnerVoiceTexts.cancel) {
                    if UserInput.allows(.standard, "settings voice download cancel") { voice.cancelDownload() }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: SkySpace.s) {
                Text(voice.downloadDescription).fixedSize(horizontal: false, vertical: true)
                if case .failed(let line) = voice.download { errorLine(line) }
                Button(OwnerVoiceTexts.downloadTitle(after: voice.download)) {
                    if UserInput.allows(.guarded, "settings voice download") { voice.startDownload() }
                }
            }
        }
    }

    private var learnRow: some View {
        let learned = voice.state.isVoiceLearned
        return LabeledContent {
            Button(learned ? OwnerVoiceTexts.learnAgain : OwnerVoiceTexts.learn) {
                if UserInput.allows(.guarded, "settings learn voice") { learn() }
            }
        } label: {
            Text(learned ? OwnerVoiceTexts.learnedTitle : OwnerVoiceTexts.learnTitle)
            Text(learned ? OwnerVoiceTexts.learnedCaption : OwnerVoiceTexts.learnCaption)
        }
    }

    private func errorLine(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(SkyColor.error)
            .fixedSize(horizontal: false, vertical: true)
    }
}
