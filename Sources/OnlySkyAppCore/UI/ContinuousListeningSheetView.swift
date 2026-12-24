// OnlySkyAppCore — the continuous-listening explanation (first activation, and whenever the listening model is
// missing): what an always-open microphone means, then «Attiva» or «Scarica e attiva» (the only place the
// model is downloaded) and «Annulla»; or, once, what changed since the owner accepted it («Ho capito», «Spegni
// l'ascolto continuo»). The confirm button is guarded (`UserInput`) and has no keyboard shortcut: switching the
// microphone on takes a genuine click, and the two buttons look alike. The text stays while the window closes (`sheet` is nil then).
import SwiftUI

public struct ContinuousListeningSheetView: View {
    @ObservedObject var model: ContinuousListeningModel
    @ObservedObject var settings: SettingsModel

    public init(model: ContinuousListeningModel, settings: SettingsModel) {
        self.model = model
        self.settings = settings
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: SkySpace.l) {
            HStack(spacing: SkySpace.m) {
                SkyOrb(mark: .listening, size: SkySize.sheetOrb)
                    .accessibilityHidden(true)
                Text(model.sheet?.title ?? ContinuousListeningModel.sheetTitle)
                    .font(SkyType.title)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: SkySpace.s + SkySpace.hair) {
                ForEach(ContinuousListeningModel.explanation(talkKey: settings.talkKey.title), id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: SkySpace.s + SkySpace.hair) {
                        Circle()
                            .fill(SkyHour.day.light)
                            .frame(width: 5, height: 5)
                            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                            .accessibilityHidden(true)
                        Text(line).lineSpacing(SkySpace.hair).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .skyCard()
            if let sheet = model.sheet {
                if let description = sheet.downloadDescription {
                    Text(description)
                        .foregroundStyle(SkyColor.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                switch sheet.phase {
                case .asking:
                    EmptyView()
                case .downloading:
                    ProgressView { Text(ContinuousListeningModel.downloadingText) }
                        .progressViewStyle(.linear)
                case .failed(let reason):
                    Text(ContinuousListeningModel.downloadFailedPrefix + reason)
                        .foregroundStyle(SkyColor.error)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: SkySpace.s) {
                    Spacer()
                    // Esc is «Annulla», never «Spegni l'ascolto continuo».
                    Button(sheet.cancelTitle) {
                        if UserInput.allows(.standard, "continuous listening \(sheet.purpose == .update ? "off" : "cancel")") { model.declineSheet() }
                    }
                    .keyboardShortcut(sheet.purpose == .update ? nil : .cancelAction)
                    Button(sheet.confirmTitle) {
                        if UserInput.allows(.guarded, "continuous listening confirm") { model.confirmSheet() }
                    }
                    .disabled(sheet.phase == .downloading)
                    .accessibilityHint(sheet.purpose == .update ? "" : StatusMenuLabels.continuousListeningHint)
                }
                .controlSize(.large)
            }
        }
        .font(SkyType.body)
        .foregroundStyle(SkyColor.text)
        .padding(SkySpace.xl)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .background(SkyColor.window)
        .tint(SkyColor.control)
    }
}
