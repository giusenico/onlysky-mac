// OnlySkyAppCore — the settings window's content (SwiftUI), in five tabs: Generale, Voce, Sicurezza, Limiti,
// Chiave API. Every control goes through `SettingsModel`, which validates, persists and enforces the safety floors.
// Defence in depth (OnlySky is also excluded from turns): every control refuses OnlySky's own synthetic input
// (`UserInput`); the mode, «ricorda», the confirmations, continuous listening at launch, the monthly cap, the
// app lists and the key buttons are guarded (also refused with no readable event). The steppers, the talk
// key and the spoken-replies toggle are standard: while a stepper is held down its repeats come from a timer,
// not from an input event.
// The mode radio shows the RUNNING session's mode (`ModeStatus`); a requested mode that is not running yet
// is labelled as pending («Agisci — attivo al termine del task in background»).
// «Tetto mensile ($)»: `SettingsModel` refuses values outside 1…1000. Raising it waits for a running
// background task, lowering it applies at once (`SessionConfiguration.isLessPermissive`).
// «Riattiva l'ascolto continuo all'avvio» only takes effect if the explanation was accepted once and the
// listening model is on disk (`ContinuousListeningModel.shouldActivateAtLaunch`).
// The look: the tabs are a strip of OnlySky's own at the top (`SettingsTabStrip`), the rows are the system's grouped
// form on OnlySky's window colour, each section led by a round symbol (`SettingsHeader`).
import AppKit
import Combine
import OnlySkyContract
import OnlySkyCore
import SwiftUI

public struct SettingsView: View {
    @ObservedObject var language: LanguageModel
    @ObservedObject var settings: SettingsModel
    @ObservedObject var apiKey: APIKeyModel
    /// The running session's mode, and a requested one still pending.
    @ObservedObject var modeStatus: ModeStatus
    @ObservedObject var continuousListening: ContinuousListeningModel
    @ObservedObject var voice: OwnerVoiceModel
    /// «Impara la mia voce…» opens its window; «Dimentica la mia voce» asks first.
    let learnVoice: () -> Void
    let forgetVoice: () -> Void
    /// «Cancella il diario…» asks first.
    let eraseLog: () -> Void
    /// Goes through the one-time "agisci" explanation when needed.
    let requestMode: (ExecutionMode) -> Void
    let apps: AppResolving

    /// Asks for a tab from outside («Aggiungi» for the missing key).
    let openTab: PassthroughSubject<SettingsTab, Never>

    @State private var tab: SettingsTab
    @State private var opened: Set<SettingsTab> = []

    public init(
        language: LanguageModel, settings: SettingsModel, apiKey: APIKeyModel, modeStatus: ModeStatus,
        continuousListening: ContinuousListeningModel, voice: OwnerVoiceModel, apps: AppResolving? = nil, initialTab: SettingsTab = .general,
        openTab: PassthroughSubject<SettingsTab, Never> = .init(),
        learnVoice: @escaping () -> Void, forgetVoice: @escaping () -> Void, eraseLog: @escaping () -> Void,
        requestMode: @escaping (ExecutionMode) -> Void
    ) {
        self.language = language
        self.settings = settings
        self.apiKey = apiKey
        self.modeStatus = modeStatus
        self.continuousListening = continuousListening
        self.voice = voice
        self.learnVoice = learnVoice
        self.forgetVoice = forgetVoice
        self.eraseLog = eraseLog
        self.apps = apps ?? LiveAppResolver.shared
        self.requestMode = requestMode
        self.openTab = openTab
        _tab = State(initialValue: initialTab)
    }

    public var body: some View {
        VStack(spacing: 0) {
            SettingsTabStrip(tab: tab, choose: open)
            // A tab opened once stays (hidden and disabled), as in a system tab view: what was typed in it is kept.
            ZStack {
                ForEach(SettingsTab.allCases.filter { opened.contains($0) || $0 == tab }) { each in
                    content(each)
                        .opacity(each == tab ? 1 : 0)
                        .disabled(each != tab)
                        .accessibilityHidden(each != tab)
                }
            }
        }
        .frame(width: SettingsTexts.windowWidth, height: SettingsTexts.windowHeight)
        .background(SkyColor.window)
        .tint(SkyColor.control)
        .onReceive(openTab) { open($0) }
    }

    /// Leaving a tab leaves its fields too: a value being typed is committed, or refused, before the tab goes.
    private func open(_ next: SettingsTab) {
        guard next != tab else { return }
        NSApp.keyWindow?.makeFirstResponder(nil)
        opened.formUnion([tab, next])
        tab = next
    }

    @ViewBuilder
    public func content(_ tab: SettingsTab) -> some View {
        switch tab {
        case .general:
            GeneralSettingsTab(language: language, settings: settings, modeStatus: modeStatus, requestMode: requestMode)
        case .voice:
            VoiceSettingsTab(
                language: language, settings: settings, continuousListening: continuousListening, voice: voice, learn: learnVoice, forget: forgetVoice
            )
        case .safety:
            SafetySettingsTab(settings: settings, apps: apps, eraseLog: eraseLog)
        case .limits:
            LimitsSettingsTab(settings: settings)
        case .apiKey:
            Form {
                Section {
                    APIKeySection(model: apiKey)
                } header: {
                    SettingsHeader(SettingsTexts.apiKeySection, symbol: "key.fill", isFirst: true)
                }
            }
            .skyForm()
        }
    }
}

/// The interface's language, the mode and «ricorda», the bar, the owner's preferences.
public struct GeneralSettingsTab: View {
    @ObservedObject var language: LanguageModel
    @ObservedObject var settings: SettingsModel
    @ObservedObject var modeStatus: ModeStatus
    let requestMode: (ExecutionMode) -> Void

    public var body: some View {
        Form {
            Section {
                Picker(
                    selection: UserInput.guarded(.standard, "settings language", get: { language.settings.chosen }, set: { language.choose($0) })
                ) {
                    Text(LanguageTexts.name(SpokenLanguages.automatic)).tag(AppLanguage?.none)
                    ForEach(AppLanguage.allCases, id: \.self) { Text(LanguageTexts.name($0)).tag(AppLanguage?.some($0)) }
                } label: {
                    Text(LanguageTexts.interfacePicker)
                    Text(LanguageTexts.interfaceCaption)
                }
            } header: {
                SettingsHeader(LanguageTexts.section, symbol: "globe", isFirst: true)
            }

            Section {
                Picker(
                    SettingsTexts.modeSection,
                    selection: UserInput.guarded(.guarded, "settings mode", get: { modeStatus.display.selected }, set: { choose($0) })
                ) {
                    Self.modeText(modeStatus.display.pendingTitle(for: .dryRun) ?? SettingsTexts.dryRunOption).tag(ExecutionMode.dryRun)
                    Self.modeText(modeStatus.display.pendingTitle(for: .act) ?? SettingsTexts.actOption).tag(ExecutionMode.act)
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                // Clicking the running mode again changes nothing for the radio, so a pending switch gets
                // its own way back.
                if let revert = modeStatus.display.revertMode {
                    HStack {
                        Label(ModeDisplay.pendingSwitchText, systemImage: "clock")
                            .foregroundStyle(SkyColor.secondary)
                        Spacer()
                        Button(ModeDisplay.cancelSwitchTitle) {
                            if UserInput.allows(.guarded, "settings cancel mode switch") { choose(revert) }
                        }
                    }
                }
                Toggle(
                    isOn: UserInput.guarded(.guarded, "settings remember act", get: { settings.rememberAct }, set: { settings.setRememberAct($0) })
                ) {
                    Text(SettingsTexts.rememberAct)
                    Text(SettingsTexts.rememberCaption)
                }
                Picker(
                    selection: UserInput.guarded(.standard, "settings pace", get: { settings.pace }, set: { settings.setPace($0) })
                ) {
                    ForEach(ActingPace.allCases) { pace in Text(pace.title).tag(pace) }
                } label: {
                    Text(SettingsTexts.pacePicker)
                    Text(SettingsTexts.paceCaption)
                }
            } header: {
                SettingsHeader(SettingsTexts.modeSection, symbol: "cursorarrow")
            }

            Section {
                Picker(
                    selection: UserInput.guarded(.standard, "settings bar place", get: { settings.barLook.place }, set: { settings.setBarPlace($0) })
                ) {
                    Text(SettingsTexts.barPlaceAutomatic).tag(BarSlot?.none)
                    ForEach(BarSlot.inReadingOrder, id: \.self) { slot in Text(slot.title).tag(BarSlot?.some(slot)) }
                } label: {
                    Text(SettingsTexts.barPlacePicker)
                    Text(SettingsTexts.barPlaceCaption)
                }
                Picker(
                    selection: UserInput.guarded(.standard, "settings bar text", get: { settings.barLook.size }, set: { settings.setBarTextSize($0) })
                ) {
                    ForEach(BarTextSize.allCases) { size in Text(size.title).tag(size) }
                } label: {
                    Text(SettingsTexts.barSizePicker)
                    Text(SettingsTexts.barSizeCaption)
                }
            } header: {
                SettingsHeader(SettingsTexts.barSection, symbol: "text.bubble")
            }

            Section {
                PreferencesBox(settings: settings)
            } header: {
                SettingsHeader(SettingsTexts.preferencesSection, symbol: "heart.fill")
            }
        }
        .skyForm()
    }

    /// The mode's name stands out from what it does; the words, and what VoiceOver says, are the same.
    static func modeText(_ title: String) -> Text {
        guard let dash = title.range(of: " — ") else { return Text(verbatim: title) }
        return Text("\(Text(verbatim: String(title[..<dash.lowerBound])).fontWeight(.semibold))\(Text(verbatim: String(title[dash.lowerBound...])))")
    }

    /// Asks for the mode outside this view update (the explanation alert is modal). The radio keeps showing
    /// the running mode: a declined explanation changes nothing, an accepted one shows «in attivazione…»
    /// until the session is rebuilt.
    private func choose(_ mode: ExecutionMode) {
        DispatchQueue.main.async { requestMode(mode) }
    }
}

/// «Voce»: the languages listened for, the talk key, quick reaction, continuous listening at launch, spoken replies. Each caption is the control's
/// second line.
struct VoiceSettingsSection: View {
    @ObservedObject var language: LanguageModel
    @ObservedObject var settings: SettingsModel
    @ObservedObject var continuousListening: ContinuousListeningModel

    var body: some View {
        Section {
            Picker(
                selection: UserInput.guarded(
                    .standard, "settings spoken language", get: { language.settings.spokenChoice }, set: { language.choose(spoken: $0) }
                )
            ) {
                ForEach([SpokenLanguages.automatic, .italian, .english, .both], id: \.self) { Text(LanguageTexts.name($0)).tag($0) }
            } label: {
                Text(LanguageTexts.spokenPicker)
                Text(LanguageTexts.spokenCaption)
            }
            Picker(
                selection: UserInput.guarded(.standard, "settings talk key", get: { settings.talkKey }, set: { settings.setTalkKey($0) })
            ) {
                ForEach(TalkKeyChoice.allCases) { key in
                    Text(key.title).tag(key)
                }
            } label: {
                Text(SettingsTexts.talkKeyPicker)
                Text(SettingsTexts.talkKeyCaption)
            }
            Picker(
                selection: UserInput.guarded(
                    .standard, "settings typing keys", get: { settings.typeShortcut }, set: { settings.setTypeShortcut($0) }
                )
            ) {
                ForEach(TypeShortcut.allCases) { shortcut in
                    Text(shortcut.title).tag(shortcut)
                }
            } label: {
                Text(SettingsTexts.typeShortcutPicker)
                Text(SettingsTexts.typeShortcutCaption)
            }
            Toggle(
                isOn: UserInput.guarded(
                    .standard, "settings quick reaction", get: { settings.quickReaction }, set: { settings.setQuickReaction($0) }
                )
            ) {
                Text(SettingsTexts.quickReactionToggle)
                Text(SettingsTexts.quickReactionCaption)
            }
            Toggle(
                isOn: UserInput.guarded(
                    .guarded, "settings continuous listening relaunch",
                    get: { continuousListening.relaunchAtLaunch }, set: { continuousListening.setRelaunchAtLaunch($0) }
                )
            ) {
                Text(ContinuousListeningModel.relaunchTitle)
                Text(ContinuousListeningModel.settingsCaption)
            }
            Toggle(
                isOn: UserInput.guarded(
                    .standard, "settings spoken replies", get: { settings.spokenReplies }, set: { settings.setSpokenReplies($0) }
                )
            ) {
                Text(RepliesTexts.spokenToggle)
                Text(RepliesTexts.status(spoken: settings.spokenReplies, alerts: settings.alertVoice))
            }
        } header: {
            SettingsHeader(SettingsTexts.voiceSection, symbol: "waveform", isFirst: true)
        }
    }
}

/// Confirmations, sensitive apps, excluded apps.
public struct SafetySettingsTab: View {
    @ObservedObject var settings: SettingsModel
    let apps: AppResolving
    let eraseLog: () -> Void

    public var body: some View {
        Form {
            Section {
                Picker(
                    ConfirmationTexts.sectionTitle,
                    selection: UserInput.guarded(
                        .guarded, "settings safety profile", get: { settings.safetyProfile }, set: { settings.setSafetyProfile($0) }
                    )
                ) {
                    ForEach(SafetyProfile.allCases, id: \.self) { profile in
                        Text(profile.title).tag(profile).accessibilityHint(profile.explanation)
                    }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                .accessibilityLabel(ConfirmationTexts.sectionTitle)
                SettingsCaption(settings.safetyProfile.explanation)
                Toggle(
                    ConfirmationTexts.soundToggle,
                    isOn: UserInput.guarded(
                        .standard, "settings approval sound", get: { settings.approvalSound }, set: { settings.setApprovalSound($0) }
                    )
                )
                Toggle(
                    ConfirmationTexts.alertVoiceToggle,
                    isOn: UserInput.guarded(.standard, "settings alert voice", get: { settings.alertVoice }, set: { settings.setAlertVoice($0) })
                )
            } header: {
                SettingsHeader(ConfirmationTexts.sectionTitle, symbol: "checkmark", isFirst: true)
            }

            Section {
                AppListView(
                    entries: AppListEntry.entries(settings.sensitiveBundleIDs, resolver: apps, isLocked: { settings.isLockedSensitive($0) }),
                    apps: apps,
                    add: { UserInput.allows(.guarded, "settings add sensitive") && settings.addSensitive($0) },
                    remove: { UserInput.allows(.guarded, "settings remove sensitive") && settings.removeSensitive($0) },
                    mayChoose: { UserInput.allows(.guarded, "settings choose sensitive app") },
                    addChosen: { UserInput.allows(.standard, "settings add chosen sensitive app") && settings.addSensitive($0) }
                )
                SettingsCaption(SettingsTexts.sensitiveCaption)
            } header: {
                SettingsHeader(SettingsTexts.sensitiveSection, symbol: "shield.fill")
            }

            Section {
                AppListView(
                    entries: AppListEntry.entries(settings.excludedBundleIDs, resolver: apps, isLocked: { settings.isLockedExcluded($0) }),
                    apps: apps,
                    add: { UserInput.allows(.guarded, "settings add excluded") && settings.addExcluded($0) },
                    remove: { UserInput.allows(.guarded, "settings remove excluded") && settings.removeExcluded($0) },
                    mayChoose: { UserInput.allows(.guarded, "settings choose excluded app") },
                    addChosen: { UserInput.allows(.standard, "settings add chosen excluded app") && settings.addExcluded($0) }
                )
                SettingsCaption(SettingsTexts.excludedCaption)
            } header: {
                SettingsHeader(SettingsTexts.excludedSection, symbol: "eye.slash.fill")
            }

            Section {
                SettingsCaption(SettingsTexts.logCaption)
                HStack {
                    Spacer()
                    Button(SettingsTexts.logErase) {
                        if UserInput.allows(.guarded, "settings erase log") { eraseLog() }
                    }
                }
            } header: {
                SettingsHeader(SettingsTexts.logSection, symbol: "book.closed.fill")
            }
        }
        .skyForm()
    }
}

/// The time a run may take and the monthly cap.
public struct LimitsSettingsTab: View {
    @ObservedObject var settings: SettingsModel

    public var body: some View {
        Form {
            Section {
                Stepper(
                    SettingsTexts.seconds(settings.limits.maxSeconds),
                    value: UserInput.guarded(.standard, "settings seconds", get: { settings.limits.maxSeconds }, set: { settings.setMaxSeconds($0) }),
                    in: SettingsModel.secondsRange, step: 10
                )
                SettingsCaption(SettingsTexts.limitsCaption)
            } header: {
                SettingsHeader(SettingsTexts.limitsSection, symbol: "gauge.with.dots.needle.33percent", isFirst: true)
            }

            Section {
                MonthlyCapField(settings: settings)
            } header: {
                SettingsHeader(SettingsTexts.monthlySection, symbol: "dollarsign")
            }
        }
        .skyForm()
    }
}

/// A section's title. The form leaves more room above a section than these short tabs need.
struct SettingsHeader: View {
    let title: String
    let symbol: String
    let isFirst: Bool

    init(_ title: String, symbol: String, isFirst: Bool = false) {
        self.title = title
        self.symbol = symbol
        self.isFirst = isFirst
    }

    var body: some View {
        SkySectionTitle(title, symbol: symbol)
            .padding(.top, isFirst ? 0 : -SkySpace.l)
    }
}

enum SettingsLayout {
    /// The groups, and the tab strip above them, from the window's sides.
    static let margin = SkySpace.l
    static let verticalMargin: CGFloat = 14
}

extension View {
    /// The system's grouped form on OnlySky's window colour.
    func skyForm() -> some View {
        formStyle(.grouped)
            .scrollContentBackground(.hidden)
            // Added to the form's own 20 pt.
            .contentMargins(.horizontal, SettingsLayout.margin - 20, for: .scrollContent)
            .contentMargins(.vertical, SettingsLayout.verticalMargin - 20, for: .scrollContent)
    }
}

/// The one short line under a section.
struct SettingsCaption: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(SkyType.caption)
            .foregroundStyle(SkyColor.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
