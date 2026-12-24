// OnlySkyAppCore — the window where OnlySky learns the owner's voice: a sentence to read, large, and which one it is; the orb
// says that it hears. It goes on by itself; «Annulla» (Esc) or the close button leave everything as it was.
import SwiftUI

public struct VoiceLearningView: View {
    @ObservedObject var model: VoiceEnrolmentModel
    @ObservedObject var voice: OwnerVoiceModel
    let animates: Bool
    /// Closes the window (which ends the learning).
    let close: () -> Void

    public init(model: VoiceEnrolmentModel, voice: OwnerVoiceModel, animates: Bool = true, close: @escaping () -> Void) {
        self.model = model
        self.voice = voice
        self.animates = animates
        self.close = close
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public var body: some View {
        VStack(alignment: .leading, spacing: SkySpace.l) {
            HStack(spacing: SkySpace.m) {
                SkyOrb(mark: mark, size: SkySize.sheetOrb, animates: animates && !reduceMotion)
                    .accessibilityHidden(true)
                Text(title)
                    .font(SkyType.title)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            switch model.phase {
            case .starting, .hearing, .checking: reading
            case .learned: line(OwnerVoiceTexts.learnedBody(onlyOwner: voice.state.onlyOwner), SkyColor.text)
            case .failed(let reason): line(reason, SkyColor.error)
            }
            HStack(spacing: SkySpace.s) {
                Spacer()
                buttons
            }
            .controlSize(.large)
        }
        .font(SkyType.body)
        .foregroundStyle(SkyColor.text)
        .padding(SkySpace.xl)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .background(SkyColor.window)
        .tint(SkyColor.control)
    }

    private var reading: some View {
        VStack(alignment: .leading, spacing: SkySpace.l) {
            line(OwnerVoiceTexts.learningIntro, SkyColor.secondary)
            VStack(alignment: .leading, spacing: SkySpace.m) {
                Text(model.progress)
                    .font(SkyType.captionStrong)
                    .foregroundStyle(SkyColor.secondary)
                Text(model.sentence)
                    .font(SkyType.hero)
                    .lineSpacing(SkySpace.xs)
                    .fixedSize(horizontal: false, vertical: true)
                    // Room for the longest: the window keeps still from one sentence to the next.
                    .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
                    .opacity(model.phase == .hearing ? 1 : 0.45)
                Text(status)
                    .foregroundStyle(model.phase == .hearing ? SkyColor.accent : SkyColor.secondary)
            }
            .skyCard()
            // Its place is always there, for the same reason.
            line(model.note ?? " ", SkyColor.warning)
                .frame(minHeight: 32, alignment: .topLeading)
                .accessibilityHidden(model.note == nil)
        }
    }

    @ViewBuilder
    private var buttons: some View {
        switch model.phase {
        case .starting, .hearing, .checking:
            Button(OwnerVoiceTexts.cancel) { act("cancel", close) }
                .keyboardShortcut(.cancelAction)
        case .learned:
            Button(OwnerVoiceTexts.done) { act("done", close) }
                .keyboardShortcut(.cancelAction)
        case .failed:
            Button(OwnerVoiceTexts.close) { act("close", close) }
                .keyboardShortcut(.cancelAction)
            // It opens the microphone.
            Button(OwnerVoiceTexts.retry) {
                if UserInput.allows(.guarded, "voice learning retry") { model.retry() }
            }
        }
    }

    private func act(_ name: String, _ action: () -> Void) {
        if UserInput.allows(.standard, "voice learning \(name)") { action() }
    }

    private func line(_ text: String, _ color: Color) -> some View {
        Text(text)
            .lineSpacing(SkySpace.hair)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var title: String {
        switch model.phase {
        case .starting, .hearing, .checking: return OwnerVoiceTexts.learningTitle
        case .learned: return OwnerVoiceTexts.learnedHeadline
        case .failed: return OwnerVoiceTexts.learningFailedTitle
        }
    }

    private var status: String {
        switch model.phase {
        case .hearing: return OwnerVoiceTexts.hearing
        case .checking: return OwnerVoiceTexts.checking
        default: return OwnerVoiceTexts.starting
        }
    }

    private var mark: BarContent.Mark {
        switch model.phase {
        case .starting, .checking: return .thinking
        case .hearing: return .listening
        case .learned: return .done
        case .failed: return .error
        }
    }
}
