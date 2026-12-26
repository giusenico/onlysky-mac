// OnlySkyAppCore — the settings' compound controls: the monthly cap field, the app lists (by name and icon,
// «Scegli app…» or a bundle ID), and the API key section (also in the onboarding window).
import AppKit
import OnlySkyContract
import SwiftUI
import UniformTypeIdentifiers

/// The monthly API spend cap, in dollars, with the decimal mark of the interface's language. The value is applied when the field
/// is committed (Return or leaving it); a value outside 1…1000 is refused and the line under it says so.
public struct MonthlyCapField: View {
    static var format: FloatingPointFormatStyle<Double> { .number.precision(.fractionLength(0...2)).locale(AppLanguage.current.locale) }

    @ObservedObject var settings: SettingsModel
    @State private var rejected = false

    public init(settings: SettingsModel) {
        self.settings = settings
    }

    public var body: some View {
        LabeledContent(SettingsModel.monthlyCapLabel) {
            TextField(
                SettingsModel.monthlyCapLabel,
                value: UserInput.guarded(.guarded, "settings monthly cap", get: { settings.monthlyCapUSD }, set: { rejected = !settings.setMonthlyCap($0) }),
                format: Self.format
            )
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .frame(width: 90)
        }
        Text(rejected ? SettingsModel.monthlyCapRejectedText : SettingsModel.monthlyCapHint)
            .font(SkyType.caption)
            .foregroundStyle(rejected ? SkyColor.warning : SkyColor.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// «Le tue preferenze»: free text, one a line, kept as it is written. What OnlySky itself types is refused.
struct PreferencesBox: View {
    /// Three lines; more of them scroll.
    static let height: CGFloat = 48

    @ObservedObject var settings: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: SkySpace.xs) {
            TextEditor(text: Binding(get: { settings.preferencesText }, set: { text in
                if UserInput.allows(.standard, "settings preferences") {
                    settings.setPreferencesText(text)
                } else {
                    // The box goes back to what it had.
                    settings.objectWillChange.send()
                }
            }))
            .font(.body)
            .scrollContentBackground(.hidden)
            .overlay(alignment: .topLeading) {
                if settings.preferencesText.isEmpty {
                    Text(SettingsTexts.preferencesPlaceholder)
                        .foregroundStyle(SkyColor.secondary.opacity(0.7))
                        // Where the editor starts its own text.
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(height: Self.height)
            .padding(.vertical, 3)
            .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: SkyRadius.field))
            .overlay(RoundedRectangle(cornerRadius: SkyRadius.field).strokeBorder(.separator))
            .accessibilityLabel(SettingsTexts.preferencesSection)
            SettingsCaption(SettingsTexts.preferencesCaption)
        }
    }
}

/// An app list: each app by name and icon (a bundle ID that is not installed is shown as it is), the owner's
/// additions on top; the locked defaults that are not installed folded into one closed row. Defaults are
/// locked, the owner's additions can be removed. «Scegli app…» opens a file panel on /Applications (`.app`
/// only); the bundle-ID field stays as the advanced way. The closures carry the guards (`SafetySettingsTab`).
struct AppListView: View {
    let entries: [AppListEntry]
    let apps: AppResolving
    let add: (String) -> Bool
    let remove: (String) -> Bool
    /// Checked when «Scegli app…» is pressed, before the panel opens.
    let mayChoose: () -> Bool
    /// Adds the app chosen in the panel.
    let addChosen: (String) -> Bool
    var pickApp: @MainActor () -> URL? = { AppPicker.chooseApplication() }

    @State private var newID = ""
    @State private var refusal: String?
    /// The folded defaults (locked, not installed): closed by default.
    @State private var showsFolded = false

    var body: some View {
        let groups = AppListEntry.grouped(entries)
        ForEach(groups.shown) { row($0) }
        if !groups.folded.isEmpty {
            DisclosureGroup(isExpanded: $showsFolded) {
                ForEach(groups.folded) { row($0) }
            } label: {
                Text(SettingsTexts.foldedTitle(groups.folded.count))
                    .foregroundStyle(SkyColor.secondary)
            }
        }
        HStack {
            Button(SettingsTexts.chooseApp, action: choose)
            TextField(SettingsTexts.bundleIDPlaceholder, text: $newID, prompt: Text(SettingsTexts.bundleIDPlaceholder))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .onSubmit(submit)
            Button(SettingsTexts.add, action: submit)
                .disabled(newID.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        if let refusal {
            Text(refusal)
                .font(SkyType.caption)
                .foregroundStyle(SkyColor.warning)
        }
    }

    private func row(_ entry: AppListEntry) -> some View {
        HStack(spacing: 8) {
            icon(entry)
            if entry.isInstalled {
                Text(verbatim: entry.name)
            } else {
                Text(verbatim: entry.name).foregroundStyle(SkyColor.secondary)
                Text(SettingsTexts.notInstalled).font(SkyType.caption).foregroundStyle(SkyColor.secondary)
            }
            Spacer()
            if entry.isLocked {
                Label(SettingsTexts.locked, systemImage: "lock.fill")
                    .labelStyle(.titleAndIcon)
                    .font(SkyType.caption)
                    .foregroundStyle(SkyColor.secondary)
            } else {
                Button(SettingsTexts.remove) { _ = remove(entry.id) }
            }
        }
        .help(entry.id)
    }

    @ViewBuilder
    private func icon(_ entry: AppListEntry) -> some View {
        if let app = entry.app {
            Image(nsImage: apps.icon(for: app))
                .resizable()
                .frame(width: 20, height: 20)
        } else {
            Image(systemName: "app.dashed")
                .frame(width: 20, height: 20)
                .foregroundStyle(SkyColor.secondary)
        }
    }

    private func submit() {
        if add(newID) {
            newID = ""
            refusal = nil
        } else {
            refusal = SettingsTexts.refused
        }
    }

    private func choose() {
        guard mayChoose(), let url = pickApp() else { return }
        if let id = AppBundle.bundleID(at: url), addChosen(id) {
            refusal = nil
        } else {
            refusal = SettingsTexts.chosenRefused
        }
    }
}

/// «Scegli app…»: a file panel on /Applications that accepts only applications (nothing is launched).
@MainActor
public enum AppPicker {
    public static func chooseApplication() -> URL? {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.application]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        panel.message = SettingsTexts.choosePanelMessage
        panel.prompt = SettingsTexts.choosePanelPrompt
        return panel.runModal() == .OK ? panel.url : nil
    }
}

/// The API key: a secure field that goes straight to the Keychain and is emptied; only "presente/assente".
public struct APIKeySection: View {
    @ObservedObject var model: APIKeyModel

    public init(model: APIKeyModel) {
        self.model = model
    }

    public var body: some View {
        LabeledContent(SettingsTexts.apiKeyStatus) {
            HStack(spacing: SkySpace.xs) {
                if model.status != .absent {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(SkyColor.success).accessibilityHidden(true)
                }
                Text(model.statusText).foregroundStyle(SkyColor.secondary)
            }
        }
        SecureField(SettingsTexts.apiKeyPlaceholder, text: $model.draft, prompt: Text(SettingsTexts.apiKeyPlaceholder))
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .onSubmit(save)
        HStack {
            Button(SettingsTexts.apiKeySave, action: save)
                .disabled(model.draft.isEmpty)
            Button(SettingsTexts.apiKeyRemove, role: .destructive) {
                if UserInput.allows(.guarded, "api key remove") { model.remove() }
            }
            .disabled(model.status == .absent)
        }
        if let message = model.message {
            Text(message).font(SkyType.caption)
        }
        VStack(alignment: .leading, spacing: SkySpace.xs) {
            Text(SettingsTexts.apiKeyCaption)
            Text(SettingsTexts.apiKeyWithout)
        }
        .font(SkyType.caption)
        .foregroundStyle(SkyColor.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// A refused save empties the field too: text that OnlySky's own input could have put there is dropped.
    private func save() {
        if UserInput.allows(.guarded, "api key save") {
            model.save()
        } else {
            model.draft = ""
        }
    }
}
