// Nothing Italian is left for somebody who chose English. Two checks, because each sees what the other cannot: the texts are read
// as they come out in English, and the source is read for Italian written outside the first argument of `tr`, so a text added
// tomorrow in one language only fails here too.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyAppCore

/// Words that are Italian and not English (so not «in», «come», «sole», «note»…), an accented vowel, or Italian quotation marks.
enum ItalianWords {
    private static let words: Set<String> = Set("""
        il lo gli le uno una di del dello della dei degli delle da dal dalla nel nella negli nelle sul sulla sugli sulle con tra fra ed che chi cui
        non sono sei ho hai ha hanno questo questa questi queste quello quella mio mia tuo tua tuoi tue suo sua ci mi ti vi al allo alla agli alle
        anche ancora già solo sempre mai ora adesso quando dove cosa niente nulla tutto tutti ogni altro altri altra altre senza dopo prima poi fino
        subito premere fare clic scorrere trascinare portare scrivere aprire attendere dire chiedere chiede passare procedere elemento punto pulsante
        casella voce riga cursore scheda immagine campo annulla riprova chiudi salva aggiungi rimuovi scegli attiva spegni scarica impara dimentica
        ascolta ascolto ferma esci apri copia incolla taglia ripeti modifica finestra nascondi seleziona fatto guida azione modalità impostazioni
        permessi microfono accessibilità schermo registrazione generale sicurezza limiti chiave spesa mese tetto lavagna diario risposta risposte
        domanda conferma conferme invia invio destro sinistra destra sinistro alto basso centro pronto penso agisco avviso errore ignorato assente
        presente concesso negato bloccato predefinita trovata piccolo normale veloce calma apro premo scorro scrivo trascino attendo riuscito
        aggiunto farei tocca sento sessione caratteri carattere posizione disponibile sconosciuta lingua automatica parli
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// The first piece of Italian in the text, or nil.
    static func first(in text: String) -> String? {
        if let mark = text.first(where: { "«»".contains($0) || "àèéìòù".contains($0.lowercased()) }) { return String(mark) }
        return text.lowercased().split { !$0.isLetter }.map(String.init).first(where: words.contains)
    }
}

@Suite("English: no Italian left in what a person reads")
@MainActor
struct EnglishWalkTests {
    @Test("The words that count as Italian")
    func detector() {
        #expect(ItalianWords.first(in: "OnlySky — Continuous Listening") == nil)
        #expect(ItalianWords.first(in: "It’s 5 in the menu; come back, note the sole one") == nil)
        #expect(ItalianWords.first(in: "Chiudi") == "chiudi")
        #expect(ItalianWords.first(in: "Tieni premuto") == nil, "one word it does not know: the source is read as well")
        #expect(ItalianWords.first(in: "Più") == "ù")
        #expect(ItalianWords.first(in: "Click «OK»") == "«")
    }

    @Test("Every text, as it comes out in English")
    func texts() {
        let left = AppLanguage.$forced.withValue(.english) {
            all.compactMap { text in ItalianWords.first(in: text).map { "\($0) in: \(text)" } }
        }
        #expect(left.isEmpty, "\(left.joined(separator: "\n"))")
    }

    /// What proves the walk reads the texts and not one language of them: in Italian it finds Italian.
    @Test("The same walk in Italian finds Italian")
    func italian() {
        let found = AppLanguage.$forced.withValue(.italian) { all.filter { ItalianWords.first(in: $0) != nil } }
        #expect(found.count > 200, "\(found.count)")
    }

    private var all: [String] { fixed + composed + approvals + bars }

    private var fixed: [String] {
        [
            ActionLine.staleTarget,
            ApprovalModel.cancelTitle, ApprovalModel.clickToFocusText, ApprovalModel.untrustedKeyText, ApprovalModel.untrustedClickText,
            ApprovalModel.scrollToReadText, ApprovalModel.mustScrollText, ApprovalModel.onlyClickText, ApprovalModel.sayStopText,
            ApprovalPrompt.typedHeader, ApprovalPrompt.actionHeading, ApprovalPrompt.plannerEmptySummary,
            ApprovalPrompt.controlCaption, ApprovalPrompt.descriptionCaption, ApprovalPrompt.unnamedControl,
            ApprovalPrompt.askedAgain, ApprovalPrompt.sendTitle, ApprovalPrompt.confirmTitle, ApprovalPrompt.locationShownText,
            ApprovalPrompt.locationUnavailableText,
            BarContent.restingText, BarContent.workingText, BarContent.hearingText,
            BarLayout.restText,
            BarReducer.listeningText, BarReducer.thinkingText, BarReducer.awaitingText, BarReducer.backgroundText,
            BarReducer.backgroundAfterHoldText, BarReducer.queuedPrefix, BarReducer.dryRunNote, BarReducer.dryRunPrefix,
            BarReducer.yourTurnTitle, BarReducer.dictatingText, BarReducer.dictatingHint, BarReducer.deniedPrefix, BarReducer.failedPrefix, BarReducer.voicePreparingTitle,
            BarReducer.voicePreparingDetail, BarReducer.voiceMissingTitle, BarReducer.voiceMissingDetail,
            BarReducer.voiceUnavailableTitle, BarReducer.continuousFailedTitle, BarReducer.ignoredPrefix,
            BarReducer.hearingPrefix,
            BoardTexts.menuTitle, BoardTexts.menuHint, BoardTexts.empty, BoardTexts.emptyStopped, BoardTexts.listening,
            BoardTexts.stopped, BoardTexts.resume, BoardTexts.stop, BoardTexts.undo, BoardTexts.copy, BoardTexts.save,
            BoardTexts.close, BoardTexts.copied, BoardTexts.notCopied, BoardTexts.saved, BoardTexts.notSaved, BoardTexts.anyName,
            CommandFieldModel.taintedTextHint, CommandFieldModel.refusedKeyHint,
            ConfirmationTexts.sectionTitle,
            ContinuousListeningModel.sheetTitle, ContinuousListeningModel.windowTitle, ContinuousListeningModel.updateTitle,
            ContinuousListeningModel.understoodTitle, ContinuousListeningModel.switchOffTitle,
            ContinuousListeningModel.activateTitle, ContinuousListeningModel.downloadAndActivateTitle,
            ContinuousListeningModel.retryTitle, ContinuousListeningModel.cancelTitle, ContinuousListeningModel.downloadingText,
            ContinuousListeningModel.downloadFailedPrefix, ContinuousListeningModel.noSessionText,
            ContinuousListeningModel.notStartedPrefix, ContinuousListeningModel.voiceNotReadyText,
            ContinuousListeningModel.relaunchTitle, ContinuousListeningModel.settingsSectionTitle,
            ContinuousListeningModel.settingsCaption,
            DisplayText.unnamedElement, DisplayText.unnamedPoint,
            LanguageTexts.section, LanguageTexts.interfacePicker, LanguageTexts.automatic, LanguageTexts.interfaceCaption,
            LanguageTexts.spokenPicker, LanguageTexts.spokenCaption,
            MainMenuTexts.hide, MainMenuTexts.quit, MainMenuTexts.edit, MainMenuTexts.undo, MainMenuTexts.redo,
            MainMenuTexts.cut, MainMenuTexts.copy, MainMenuTexts.paste, MainMenuTexts.selectAll, MainMenuTexts.window,
            MainMenuTexts.close, MainMenuTexts.minimize,
            ModeDisplay.switchingSuffix, ModeDisplay.cancelSwitchTitle, ModeDisplay.pendingSwitchText,
            ModeTexts.explanationTitle, ModeTexts.explanationBody, ModeTexts.stayButton, ModeTexts.activateButton,
            ModeTexts.onboardingIntro, ModeTexts.onboardingTryTitle,
            OnboardingTexts.windowTitle, OnboardingTexts.welcome, OnboardingTexts.permissions, OnboardingTexts.permissionsNote,
            OnboardingTexts.voice, OnboardingTexts.apiKey, OnboardingTexts.tryIt, OnboardingTexts.close,
            OnboardingTexts.voiceToDownload, OnboardingTexts.voicePreparing, OnboardingTexts.voiceReady, OnboardingTexts.retry,
            OwnerVoiceTexts.section, OwnerVoiceTexts.purpose, OwnerVoiceTexts.convenience, OwnerVoiceTexts.download,
            OwnerVoiceTexts.retry, OwnerVoiceTexts.cancel, OwnerVoiceTexts.learn, OwnerVoiceTexts.learnTitle,
            OwnerVoiceTexts.learnCaption, OwnerVoiceTexts.learnAgain, OwnerVoiceTexts.learnedTitle,
            OwnerVoiceTexts.learnedCaption, OwnerVoiceTexts.onlyOwner, OwnerVoiceTexts.forget, OwnerVoiceTexts.forgetQuestion,
            OwnerVoiceTexts.forgetExplanation, OwnerVoiceTexts.forgetConfirm, OwnerVoiceTexts.noSession,
            OwnerVoiceTexts.downloadInterrupted, OwnerVoiceTexts.windowTitle, OwnerVoiceTexts.learningTitle,
            OwnerVoiceTexts.learningIntro, OwnerVoiceTexts.starting, OwnerVoiceTexts.hearing, OwnerVoiceTexts.checking,
            OwnerVoiceTexts.earlierDropped, OwnerVoiceTexts.learnedHeadline, OwnerVoiceTexts.learningFailedTitle,
            OwnerVoiceTexts.learningStopped, OwnerVoiceTexts.done, OwnerVoiceTexts.close,
            RepliesTexts.sectionTitle, RepliesTexts.spokenToggle,
            SessionCoordinator.backgroundInterruptedNotice(tasks: 1), SessionCoordinator.backgroundInterruptedNotice(tasks: 2),
            SessionCoordinator.turnAndBackgroundInterruptedNotice(tasks: 1), SessionCoordinator.turnAndBackgroundInterruptedNotice(tasks: 3),
            SettingsModel.monthlyCapLabel, SettingsModel.monthlyCapHint,
            SettingsModel.monthlyCapRejectedText,
            SettingsTexts.windowTitle, SettingsTexts.modeSection, SettingsTexts.dryRunOption, SettingsTexts.actOption,
            SettingsTexts.rememberAct, SettingsTexts.rememberCaption, SettingsTexts.barSection, SettingsTexts.barPlacePicker,
            SettingsTexts.barPlaceCaption, SettingsTexts.barPlaceAutomatic, SettingsTexts.barSizePicker,
            SettingsTexts.barSizeCaption, SettingsTexts.preferencesSection, SettingsTexts.preferencesPlaceholder,
            SettingsTexts.preferencesCaption, SettingsTexts.voiceSection, SettingsTexts.quickReactionToggle,
            SettingsTexts.quickReactionCaption, ConfirmationTexts.soundToggle, ConfirmationTexts.alertVoiceToggle, SettingsTexts.talkKeyPicker, SettingsTexts.talkKeyCaption,
            SettingsTexts.limitsSection, SettingsTexts.limitsCaption, SettingsTexts.monthlySection,
            SettingsTexts.pacePicker, SettingsTexts.paceCaption, SettingsTexts.excludedSection, SettingsTexts.excludedCaption,
            SettingsTexts.sensitiveSection, SettingsTexts.sensitiveCaption, SettingsTexts.chooseApp,
            SettingsTexts.choosePanelMessage, SettingsTexts.choosePanelPrompt, SettingsTexts.bundleIDPlaceholder,
            SettingsTexts.add, SettingsTexts.remove, SettingsTexts.locked, SettingsTexts.notInstalled, SettingsTexts.refused,
            SettingsTexts.chosenRefused, SettingsTexts.apiKeySection, SettingsTexts.apiKeyStatus,
            SettingsTexts.apiKeyPlaceholder, SettingsTexts.apiKeySave, SettingsTexts.apiKeyRemove, SettingsTexts.apiKeyCaption, SettingsTexts.apiKeyWithout,
            SpendPresentation.sectionTitle, SpendPresentation.warningText, SpendPresentation.reachedText,
            SpendPresentation.unreadableTitle,
            StatusMenuLabels.more, StatusMenuLabels.permissionsAndVoice, StatusMenuLabels.permissionsAndVoicePath,
            StatusMenuLabels.settings, StatusMenuLabels.journal, StatusMenuLabels.quit, StatusMenuLabels.stop,
            StatusMenuLabels.continuousListening, StatusMenuLabels.continuousListeningHint, StatusMenuLabels.commandPlaceholder,
            StatusMenuLabels.lastReply, StatusMenuLabels.lastReplyWindowTitle,
            MenuPanelTexts.typeHere, MenuPanelTexts.stop, MenuPanelTexts.voicePreparing, MenuPanelTexts.going, MenuPanelTexts.readWhole,
            MenuPanelTexts.removeAlerts, MenuPanelTexts.help, MenuPanelTexts.onlyMe,
            VoicePreparationModel.downloadButtonTitle,
        ]
    }

    /// The texts with a case or a number in them.
    private var composed: [String] {
        let modes: [ExecutionMode] = [.dryRun, .act]
        let states: [SessionState] = [.idle, .listening, .thinking, .acting, .awaitingConfirmation]
        let phases: [VoicePreparationModel.Phase] = [.notPrepared, .preparing, .ready, .failed("offline")]
        var texts = SettingsTab.allCases.map(\.title) + BarContent.Mark.allCases.map(\.name) + ActingPace.allCases.map(\.title)
        texts += BarTextSize.allCases.map(\.title) + BarSlot.allCases.flatMap { [$0.title, $0.words] }
        texts += TalkKeyChoice.allCases.flatMap { [$0.title, $0.shortName] }
        texts += modes.flatMap { [DisplayText.modeName($0), ModeDisplay.name(of: $0), ModeTexts.menuTitle($0)] }
        for state in states {
            for (phase, listening) in phases.flatMap({ phase in [false, true].map { (phase, $0) } }) {
                var snapshot = MenuSnapshot()
                (snapshot.state, snapshot.listening, snapshot.voice, snapshot.continuousListening) = (state, true, phase, listening)
                for active in [false, listening] {
                    snapshot.continuousListeningActive = active
                    let head = MenuHead(snapshot)
                    texts += [head.title, head.detail]
                }
            }
        }
        texts += [MenuNeed.startError("offline"), .talkKey, .apiKey, .voiceDownload, .voiceFailed].flatMap { [$0.title, $0.detail, $0.button] }
        texts += modes.flatMap { [MenuPanelTexts.caption(ModeDisplay(running: $0, desired: $0)), MenuPanelTexts.caption(ModeDisplay(running: $0, desired: .act))] }
        let now = Date(timeIntervalSince1970: 1_000_000)
        texts += [0, 60, 240, 7200].map { MenuRow.since(now - $0, now: now) } + [0, 30, 300, 3600, 7500].compactMap { MenuRow.until(now + $0, now: now) }
        texts += [MenuRow.Kind.task(UUID()), .alert(1)].map { MenuRow(id: $0, text: "", detail: nil).removal }
        texts += [VoicePreparationModel.failureText("offline")]
        texts += TalkKeyChoice.allCases.flatMap { ContinuousListeningModel.explanation(talkKey: $0.title) }
        for kind in [PermissionKind.accessibility, .screenRecording, .microphone, .inputMonitoring] {
            for state in [PermissionState.granted, .denied, .notDetermined] {
                let row = PermissionRow(kind: kind, state: state)
                texts += [row.title, row.purpose, row.statusText]
            }
        }
        texts += [PermissionAction.request.title, PermissionAction.openSettings.title]
        texts += [SafetyProfile.relaxed, .strict].flatMap { [$0.title, $0.explanation] }
        texts += [false, true].flatMap {
            [RepliesTexts.status(spoken: false, alerts: $0), RepliesTexts.status(spoken: true, alerts: $0), OwnerVoiceTexts.onlyOwnerCaption(available: $0), OwnerVoiceTexts.learnedBody(onlyOwner: $0)]
        }
        texts += [
            OwnerVoiceTexts.downloading(percent: 40), OwnerVoiceTexts.downloadTitle(after: .idle), OwnerVoiceTexts.downloadTitle(after: .failed("offline")),
            OwnerVoiceTexts.downloadFailed("offline"), OwnerVoiceTexts.forgetFailed("offline"), OwnerVoiceTexts.progress(2, of: 5),
            SettingsTexts.seconds(120), SettingsTexts.foldedTitle(1), SettingsTexts.foldedTitle(11), LanguageTexts.name(SpokenLanguages.automatic),
            ApprovalModel.heardText("yes, go ahead"), BoardTexts.fileName(title: ""), BoardTexts.summary(BoardDiagram()),
        ]
        for (spent, cap) in [(12.3, 100.0), (1_234.5, 2_000), (85, 100), (100, 100)] {
            let row = SpendPresentation(MonthlySpend(month: "2026-12", spentUSD: spent, capUSD: cap))
            texts += [row.title, row.accessibilityText]
        }
        texts += [ScrollDirection.up, .down, .left, .right].map(DisplayText.directionText)
        texts += ["return", "escape", "tab", "space", "delete", "up", "down", "left", "right", "home", "end", "pageup", "pagedown"].map(DisplayText.keyName)
        texts += VoiceEnrolmentModel.sentences(in: .english) + VoiceEnrolmentModel.sentences(in: AppLanguage.current)
        return texts
    }

    /// The approval panel's lines, for the gate and for the planner.
    private var approvals: [String] {
        ApprovalScenes.all.flatMap { _, request -> [String] in
            let prompt = ApprovalPrompt(id: 1, request: request, deadline: Date())
            return [prompt.headingText, prompt.actionText, prompt.appName, prompt.reasonText, prompt.approveTitle, prompt.boxHeader]
                + [prompt.typedCountText, prompt.targetText, prompt.controlText, prompt.askedAgainText, prompt.sendNote, prompt.plannerSummary].compactMap(\.self)
        }
    }

    /// The bar in all its states, and every action in both modes.
    private var bars: [String] {
        let actions: [Action] = [
            .press(1), .clickElement(1), .clickPoint(x: 1, y: 2), .type(element: 1, text: "hello"), .key(KeyChord(modifiers: [.cmd], key: "return")),
            .scroll(.down, amount: 3, modifiers: [.cmd]), .holdKey(KeyChord(modifiers: [], key: "right"), ms: 500),
            .stroke(points: [StrokePoint(x: 1, y: 2)], holdMs: 500, smooth: false, modifiers: []),
            .stroke(points: [StrokePoint(x: 1, y: 2), StrokePoint(x: 30, y: 2)], holdMs: 0, smooth: false, modifiers: [.shift]), .wait(ms: 500), .open(app: "Safari"), .movePointer(x: 1, y: 2),
            .pointerClick(x: 1, y: 2, button: .left, count: 2, modifiers: []), .pointerClick(x: 1, y: 2, button: .right, count: 1, modifiers: [.cmd]),
            .drag(fromX: 1, fromY: 2, toX: 3, toY: 4, modifiers: [.alt]),
        ]
        let roles = [
            "AXButton", "AXLink", "AXTextField", "AXSecureTextField", "AXCheckBox", "AXRadioButton", "AXMenuItem", "AXMenuBarItem", "AXPopUpButton",
            "AXImage", "AXCell", "AXStaticText", "AXSlider", "AXDisclosureTriangle", "AXTab",
        ]
        let targets = [ActionTarget.unknown, ActionTarget(label: "Bluetooth", role: "AXCheckBox")] + roles.map { ActionTarget(label: nil, role: $0) }
        let lines = actions.flatMap { action in
            targets.flatMap { [ActionLine.text(for: action, target: $0), ActionLine.phrase(for: action, target: $0)].compactMap(\.self) }
        }
        return lines + BarScenes.all.compactMap(\.1).flatMap { [$0.text, $0.actionLine, $0.detail, $0.note].compactMap(\.self) }
    }
}

// MARK: - The source

/// Reads the string literals of a Swift file, and whether each is Italian on purpose: written in the first argument of `tr`.
struct LiteralReader {
    struct Literal: Equatable {
        var text: String
        var isItalianSide: Bool
        var line: Int
    }

    private struct Bracket { var isTr: Bool; var argument = 0 }

    private let source: [Character]
    private var index = 0
    private var line = 1
    private var brackets: [Bracket] = []
    private(set) var literals: [Literal] = []

    static func read(_ source: String) -> [Literal] {
        var reader = LiteralReader(source: Array(source))
        reader.code(untilClosed: false)
        return reader.literals
    }

    private init(source: [Character]) { self.source = source }

    private func at(_ text: String, _ offset: Int = 0) -> Bool {
        let start = index + offset
        return start + text.count <= source.count && zip(text, source[start...]).allSatisfy { $0 == $1 }
    }

    private mutating func advance(_ count: Int = 1) {
        for _ in 0..<count where index < source.count {
            if source[index].isNewline { line += 1 }
            index += 1
        }
    }

    /// `tr(` as a call of its own: not the end of a longer name, not a member.
    private var opensTr: Bool {
        guard index >= 2, source[index - 1] == "r", source[index - 2] == "t" else { return false }
        guard index >= 3 else { return true }
        let before = source[index - 3]
        return !(before.isLetter || before.isNumber || before == "_" || before == ".")
    }

    /// Code, up to the end or to the bracket that closes the one just opened.
    private mutating func code(untilClosed: Bool) {
        let depth = brackets.count
        while index < source.count {
            if at("//") {
                while index < source.count, !source[index].isNewline { advance() }
            } else if at("/*") {
                while index < source.count, !at("*/") { advance() }
                advance(2)
            } else if source[index] == "\"" || opensRaw {
                string()
            } else if "([{".contains(source[index]) {
                brackets.append(Bracket(isTr: source[index] == "(" && opensTr))
                advance()
            } else if ")]}".contains(source[index]) {
                if !brackets.isEmpty { brackets.removeLast() }
                advance()
                if untilClosed, brackets.count < depth { return }
            } else {
                if source[index] == ",", let last = brackets.indices.last { brackets[last].argument += 1 }
                advance()
            }
        }
    }

    private var opensRaw: Bool {
        guard source[index] == "#" else { return false }
        var next = index
        while next < source.count, source[next] == "#" { next += 1 }
        return next < source.count && source[next] == "\""
    }

    private mutating func string() {
        let start = line
        var hashes = ""
        while source[index] == "#" { hashes += "#"; advance() }
        let quote = at("\"\"\"") ? "\"\"\"" : "\""
        advance(quote.count)
        let isItalianSide = brackets.contains { $0.isTr && $0.argument == 0 }
        var text = ""
        while index < source.count, !at(quote + hashes) {
            if at("\\" + hashes + "(") {
                advance(1 + hashes.count)
                brackets.append(Bracket(isTr: false))
                advance()
                code(untilClosed: true)
                text += " "
            } else if at("\\" + hashes) {
                advance(1 + hashes.count)
                advance()
                text += " "
            } else {
                text.append(source[index])
                advance()
            }
        }
        advance(quote.count + hashes.count)
        literals.append(Literal(text: text, isItalianSide: isItalianSide, line: start))
    }
}

@Suite("English: no Italian written outside its place in the source")
struct EnglishSourceTests {
    @Test("Reading the literals")
    func reader() {
        let source = #"""
        // "commento"
        let a = "Chiudi"
        let b = tr("Apri \(x ? "ora" : "poi")", "Open \(x ? "adesso" : "later")")
        let c = control("Salva"), d = [tr("uno, due", "one"), "tre"]
        """#
        let read = LiteralReader.read(source)
        #expect(read.filter { !$0.isItalianSide }.map(\.text) == ["Chiudi", "adesso", "later", "Open  ", "Salva", "one", "tre"])
        #expect(read.filter(\.isItalianSide).map(\.text) == ["ora", "poi", "Apri  ", "uno, due"])
        #expect(read.first?.line == 2)
    }

    /// Italian that stays Italian: the words the approval panel looks for in a button's name (both languages, whatever the
    /// interface's), and the sentences an Italian speaker reads aloud.
    private static let meant = Set(["invia", "invio", "invio di ", "ora", "adesso"] + VoiceEnrolmentModel.sentences(in: .italian))

    @Test("Only the words that are read or said in Italian are left")
    func source() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var files = 0
        var left: [String] = []
        for folder in ["OnlySkyAppCore", "OnlySkyApp"] {
            let base = root.appendingPathComponent("Sources/\(folder)")
            for case let file as URL in try #require(FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)) where file.pathExtension == "swift" {
                files += 1
                for literal in LiteralReader.read(try String(contentsOf: file, encoding: .utf8)) where !literal.isItalianSide {
                    guard !Self.meant.contains(literal.text), let word = ItalianWords.first(in: literal.text), !"«»".contains(word) else { continue }
                    left.append("\(file.lastPathComponent):\(literal.line): \(word) in “\(literal.text)”")
                }
            }
        }
        #expect(files > 50, "the sources were found")
        #expect(left.isEmpty, "\(left.joined(separator: "\n"))")
    }
}
