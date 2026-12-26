// The Kit with the interface in English: nothing Italian is left in what a person reads, and what is recognised by its text is recognised in
// both languages (the owner may change language with a turn, a memory or a journal written in the other one).
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

func inEnglish<T>(_ body: () throws -> T) rethrows -> T { try AppLanguage.$forced.withValue(.english, operation: body) }

@Suite("English: the texts of the Kit")
struct EnglishKitTextsTests {
    private struct Failure: LocalizedError { var errorDescription: String? { "x" } }
    private static let error = Failure()

    private static func messages() -> [String] {
        let limits = RunLimits()
        let button = element(1, "AXButton", "", x: 0, y: 0, width: 10, height: 10)
        let models: [ClaudeError] = [
            .missingKey, .unauthorized, .rateLimited(retryAfter: nil), .rateLimited(retryAfter: 3), .overloaded, .http(500),
            .api(status: 400, type: "x", message: ""), .transport("x"), .malformedStream,
        ]
        let refusals: [OwnerVoiceEnrolment.Refusal] = [.tooShort, .tooQuiet, .unlikeTheOthers]
        let boards: [BoardCommand] = [.close, .stop, .resume, .clear, .undo, .copy]
        let ignored: [OpenMicIgnoreReason] = [.empty, .tooShort, .filler, .notARequest, .acknowledgement, .approvalLike]
        let lines: [ActionParseError] = [.empty, .unknownVerb("x"), .malformed("x")]
        let run: [String] = [
            Messages.missingKey, Messages.plannerNeeded, Messages.model(Self.error), Messages.model(URLError(.timedOut)), Messages.backgroundUsesAPICredit,
            Messages.planInterrupted, Messages.secureInputOn, Messages.secureInputNoLook, Messages.keyRejected, Messages.snapshotUnavailable(Self.error),
            Messages.inputWithoutScreen(.key(KeyChord(modifiers: [], key: "a")), Self.error), Messages.inputWithoutScreen(.type(element: nil, text: "x"), nil),
            Messages.snapshotRefreshFailed(Self.error), Messages.missingElement(3), Messages.changedElement(3), Messages.dryRunConfirmation("x"),
            Messages.notConfirmed("x"), Messages.confirmationTimedOut, Messages.confirmationCorrected, Messages.plannerConfirmationCorrected,
            Messages.denied("x"), Messages.notFrontmost("Foo"), Messages.notBackAfterPanel("Foo"), Messages.changedAfterApproval, Messages.sendsOtherText, Messages.textKeepsChanging,
            Messages.focusChangedBeforeAction, Messages.changedAfterConfirmation("x"), Messages.clickPointReserved, Messages.dropOnTrash(on: nil),
            Messages.dropOnTrash(on: "“x”"), Messages.dropUpload(on: nil), Messages.dropUpload(on: "“x”"), Messages.dragUnidentifiedEnd,
            Messages.dropTargetMissing, Messages.alternateClick, Messages.invalidClickCount, Messages.actionFailed("x"), Messages.staleNoReplan,
            Messages.staleTwice, Messages.targetGone, Messages.limit(.time, limits, performed: 0), Messages.limit(.spend, limits, performed: 1),
            Messages.limit(.time, limits, performed: 4), Messages.limit(.time, limits, performed: 4, modelAway: true), Messages.turnOver, Messages.excludedApp, Messages.monthlyWarning(spentUSD: 8, capUSD: 10),
            Messages.monthlyCapReached(spentUSD: 10, capUSD: 10), Messages.monthlyLedgerUnreadable("/x"), Messages.journalNotWritten,
            Messages.monthlyLedgerUnwritable("/x", Self.error), Messages.cancelled, Messages.stoppedByVoice, Messages.suspendedByUser,
            Messages.pausedForHands, Messages.goesOnAfterHands, Messages.staysPaused, Messages.handsNote, Messages.replacedByCommand,
            Messages.changedByOwner, Messages.leftForInstruction, Messages.heldForWords, Messages.bargeIn, Messages.pausedByVoice, Messages.voiceUnavailable(Self.error),
            Messages.microphoneUnavailable(Self.error), Messages.transcriptionFailed(Self.error), Messages.nothingHeard,
        ]
        let toPlanner: [String] = [
            Messages.searching("x", in: "Safari"), Messages.searchFieldUnknown(in: "Safari"), Messages.searchLeftToPlanner("x", in: "Safari"),
            Messages.missingAppLeftToPlanner("Foo"), Messages.undoneLeftToPlanner("x"), Messages.restLeftToPlanner, Messages.notTheirWords,
            Messages.typeTheirWords("x"), Messages.correctedToPlanner, Messages.openedAhead("Foo"), Messages.leftOpenedApp("Foo"),
            Messages.drawnNow(ScreenDrawing(card: ScreenDrawing.Card(title: "x", rows: [ScreenDrawing.Row("x", done: true)]))),
        ]
        let talk: [String] = [
            Messages.remembered("x", whileRunning: false), Messages.remembered("x", whileRunning: true), Messages.allRemembered(["x", "y"]),
            Messages.nothingRemembered, Messages.forgotten(["x"]), Messages.forgotten(["x", "y"]), Messages.nothingToForget, Messages.preferencesFull,
            Messages.preferenceTooLong, Messages.confirmationsStay, Messages.preferencesOfOwner, Messages.offerToLook, Messages.lookOnly,
            Messages.lookOnlyNote, Messages.offerDeclined, Messages.needsMacLater, Messages.needsMacSoon, Messages.notDone(["x"]), Messages.notDone(["x", "y"]),
        ]
        let listening: [String] = [
            Messages.listeningUnavailable, Messages.listeningNotStarted(Self.error), Messages.listeningVoicePreparing, Messages.listeningVoiceUnavailable("x"),
            Messages.listeningEnded, Messages.listeningEnded(Self.error), Messages.listeningLost, Messages.listeningBack, Messages.recogniserFailing,
            Messages.boardListening, Messages.boardSubject, Messages.boardSubjectOnly, Messages.boardChanging, Messages.boardSettingsChanged,
            Messages.boardIdle, Messages.listeningOffBySpeech, Messages.listeningOffByEscape, Messages.ignoredSpeech("x", Messages.ignoredLocked),
            Messages.ignoredWhileRunning, Messages.ignoredTurnOver, Messages.ignoredOvertaken, Messages.ignoredNotSure, Messages.ignoredRateLimited,
            Messages.typedNotTaken("x"), Messages.ignoredQueueFull, Messages.ignoredDuringConfirmation,
        ]
        let voices: [String] = [
            Messages.refusedOtherVoice, Messages.refusedUnsureVoice, Messages.refusedVoiceLoading, Messages.speakerModeNotSure, Messages.speakerModeByHand,
            Messages.microphoneSilent, Messages.learnVoiceFirst, Messages.voiceModelFirst, Messages.onlyOwnerOn, Messages.onlyOwnerOff, Messages.onlyOwnerGone,
            Messages.onlyOwnerForgotten, Messages.speakerUnavailable, Messages.enrolmentUnclear, Messages.enrolmentStopped, Messages.enrolmentMicrophoneOff,
            Messages.enrolmentReplaced, Messages.enrolmentFailed(Self.error),
            Messages.rememberedLater, Messages.memoryUnchanged, MemoryQuestion.remember, MemoryQuestion.forget,
        ]
        let planner: [String] = [
            Messages.guidanceStarting, Messages.guidanceEndedByEscape, Messages.guidanceRunCap(seconds: 45), Messages.guidanceRunCap(seconds: 60),
            Messages.guidanceRunCap(seconds: 600), Messages.teachingEndedByEscape, Messages.teachingCap(seconds: 600), Messages.secureInputMidRun(guided: true),
            Messages.secureInputMidRun(guided: false), Messages.unknownElementAtPoint, Messages.plannerDone(nil), Messages.screenCaptureFailed(Self.error),
            Messages.screenBeforeClickFailed(Self.error), Messages.screenBeforeCaptureFailed(Self.error), Messages.captureExcludedApp("Foo"),
            Messages.behindOwnWindow, Messages.ownWindowStillInFront, Messages.windowOffScreen, Messages.displaysChanged, Messages.waitingForApp(""), Messages.waitingForApp("Foo"),
            Messages.modelAway, Messages.emptyTableForPlanner, Messages.plannerStarting, Messages.screenChangedSinceScreenshot, Messages.screenChangedTwice,
            Messages.openedAppNotFrontmost("Foo"), Messages.memoryRefused, Messages.unidentifiedPoint(in: nil), Messages.unidentifiedPoint(in: button),
            Messages.keyUnreadable, Messages.backgroundDryRun("x"), Messages.backgroundStarted("x"), Messages.backgroundBusy, Messages.backgroundFinished("x", "y"), Messages.backgroundFinished("x", "y", files: ["a.md"]), Messages.backgroundFinished("x", "", files: ["a.md", "b.md"]), Messages.taskFileOpened("x"), Messages.taskFolderShown(nil), Messages.taskFolderShown("x"), Messages.taskFilesGone,
            Messages.backgroundsCancelled(2), Messages.backgroundsContinue, Messages.backgroundTasks([]), Messages.backgroundTasks(["x"]), Messages.backgroundTasks(["x", "y"], minutes: [1, 3]), Messages.backgroundStopped("x"), Messages.backgroundWhich(["x", "y"]),
            Messages.folderMissing(""), Messages.folderMissing("x"), Messages.folderAmbiguous("x", ["y", "z"]), Messages.folderSeveral, Messages.folderTooMany(room: 3), Messages.folderTooMany(room: 2), Messages.folderTooMany(room: 1), Messages.folderForbidden,
            Messages.folderAtWork("x"), Messages.folderUndone(FolderUndo(restored: 2, left: 0)), Messages.folderUndone(FolderUndo(restored: 1, left: 1)),
            Messages.folderUndone(FolderUndo(restored: 0, left: 2)), Messages.folderUndoStopped(FolderUndo(restored: 1, left: 0)), Messages.folderUndoStopped(FolderUndo(restored: 2, left: 0)), SafetyGate.folderWorkTitle("x", several: false), SafetyGate.folderWorkTitle("x", several: true), SafetyGate.folderWorkTitle("x", leaving: SafetyGate.leftAlone(["a", "b", "c", "d", "e"]), several: true), SafetyGate.folderWorkTerms(several: false, once: false), SafetyGate.folderWorkTerms(several: true, once: false), SafetyGate.folderWorkTerms(several: false, once: true),
            Messages.folderExceptionMissing("x"), Messages.backgroundStarted("x", leaving: ["y"]),
            Messages.backgroundFailed("x", "y"), Messages.backgroundCancelled, Messages.backgroundContinues, Messages.backgroundEndedEarly,
            Messages.plannerEndedWithoutReply(performed: 0), Messages.plannerEndedWithoutReply(performed: 1), Messages.plannerEndedWithoutReply(performed: 2),
            Messages.plannerEndedEarly("x", performed: 0, resumable: true), Messages.plannerEndedEarly("", performed: 1, resumable: false),
            Messages.plannerEndedEarly("", performed: 2, resumable: true), Messages.memoryNoReply, Messages.dryRunPlannerConfirmation("x"),
            Messages.plannerNotConfirmed(timedOut: true), Messages.plannerNotConfirmed(timedOut: false), PlannerConfirmationText.heading,
            Session.settingsChangedLine,
        ]
        return models.map(Messages.model) + lines.map(Messages.invalidLine) + refusals.map(Messages.enrolmentRefused) + boards.map(Messages.board)
            + ignored.map(Messages.ignored) + run + toPlanner + talk + listening + voices + planner + alerts()
    }

    private static func alerts() -> [String] {
        let foo = AlertApp(name: "Foo", bundleID: "a.b")
        let now = Date(timeIntervalSince1970: 1_000_000)
        let checks: [AlertCheck] = [
            .textAppears("x", app: foo), .textDisappears("x", app: foo), .appOpens(foo), .appQuits(foo), .downloadFinishes(named: nil), .downloadFinishes(named: "x"),
            .time(now), .time(now + 86_400), .time(now + 5 * 86_400), .screen("x", app: nil),
        ] + AwaitedSound.allCases.map(AlertCheck.sound)
        return checks.flatMap { check in
            [
                Messages.alertSet(check, purpose: .tell, timesLeft: nil, now: now), Messages.alertSet(check, purpose: .act, timesLeft: 1, now: now),
                Messages.alertSet(check, purpose: .reminder("x"), timesLeft: 20, now: now),
                Messages.alertHappened(check, purpose: .tell, words: "x", now: now), Messages.alertAlreadySo(check, acts: true),
            ].filter { !$0.isEmpty }
        } + [AlertPurpose.timer(seconds: 3_661, label: nil), .timer(seconds: 61, label: nil), .reminder("x"), .wake, .tell].flatMap { purpose in
            [Messages.alertSet(.time(now), purpose: purpose, timesLeft: nil, now: now), Messages.alertHappened(.time(now), purpose: purpose, words: "x", now: now), Messages.alertRemoved(purpose, line: "x"), Messages.alertHappened(.time(now), purpose: purpose, words: "x", now: now + 3_600)]
        } + [
            Messages.alertNote, Messages.alertNotDone("x"), Messages.alertNotDone("x", at: now), Messages.alertOver("x"), Messages.soundsNeedListening, Messages.soundAlertNeedsListening, Messages.noAlerts, Messages.alertList(["x"]),
            Messages.alertList(["x", "y"]), Messages.whichAlert(["x", "y"]), Messages.timeLeft([(.timer(seconds: 60, label: nil), 61)]), Messages.tooManyAlerts(5), Messages.alertNextTime, Messages.alertNeedsOpen, Messages.alertNotDoneLocked(.clap, words: "x"), Messages.alertElsewhere("x"), Messages.alertNeedsPlace, Messages.soundAlertAsks, Messages.alertNeedsSound, Messages.alertNeedsOwnSounds, Messages.alertNoDownload, Messages.askingForDownloads, Messages.alertUsedUp("x"), Messages.alertsRemoved(1), Messages.alertsRemoved(2),
            Messages.alertsRemovedByEscape(1), Messages.alertsRemovedByEscape(2), Messages.alertsGoneWithSettings(1), Messages.alertsGoneWithSettings(2), Messages.alertsLostToSettings(["x"]), Messages.alertsLostToSettings(["x", "y"]),
        ]
    }

    private static func reports() -> [String] {
        let settings = SharedSettings(
            excludedAdditions: ["a.b"], sensitiveAdditions: ["c.d"],
            pickedUp: [
                SharedSettings.Key.maxSeconds, SharedSettings.Key.monthlyCapUSD, SharedSettings.Key.excludedAdditions, SharedSettings.Key.sensitiveAdditions,
                SharedSettings.Key.safetyProfile, SharedSettings.Key.spokenReplies, SharedSettings.Key.quickReaction,
            ],
            spokenReplies: true
        )
        let journal = JournalReport.aggregate(["{", ""])
        return settings.summary + settings.effectiveLines + SharedSettings().summary + SharedSettings().effectiveLines
            + [SharedSettings.describe(.strict)] + journal.rendered(days: 7) + JournalReport.aggregate([]).rendered(days: 1)
    }

    private static let actions: [Action] = [
        .press(1), .clickElement(1), .clickPoint(x: 1, y: 1), .pointerClick(x: 1, y: 1, button: .left, count: 2, modifiers: [.cmd]),
        .pointerClick(x: 1, y: 1, button: .right, count: 1, modifiers: []), .pointerClick(x: 1, y: 1, button: .middle, count: 3, modifiers: []),
        .drag(fromX: 1, fromY: 1, toX: 2, toY: 2, modifiers: [.alt]), .movePointer(x: 1, y: 1), .type(element: 1, text: "x"),
        .stroke(points: [StrokePoint(x: 1, y: 1)], holdMs: 500, smooth: false, modifiers: [.alt]), .holdKey(KeyChord(modifiers: [], key: "pagedown"), ms: 500),
        .stroke(points: [StrokePoint(x: 1, y: 1), StrokePoint(x: 2, y: 2)], holdMs: 0, smooth: true, modifiers: []), .scroll(.up, amount: 3, modifiers: [.cmd]),
        .key(KeyChord(modifiers: [.cmd], key: "return")), .key(KeyChord(modifiers: [], key: "pagedown")), .scroll(.up, amount: 3), .scroll(.down, amount: 3),
        .scroll(.left, amount: 3), .scroll(.right, amount: 3), .open(app: "Foo"), .wait(ms: 5), .say("x"), .ask("x"), .escalate, .done,
    ]

    private static func eventLines() -> [String] {
        let match = ElementMatch(element: element(1, "AXButton", "", x: 0, y: 0, width: 1, height: 1), score: 1, action: .press(1))
        let routes: [Route] = [.stop, .instant([.scroll(.down, amount: 3)]), .webSearch("x"), .element(match), .executor, .planner, .background("x")]
        let states: [SessionState] = [.idle, .listening, .thinking, .acting, .awaitingConfirmation, .background]
        let statuses: [ContinuousListeningStatus] = [.off, .starting, .on, .failed("x")]
        let voices: [VoiceStatus] = [.preparing, .ready, .unavailable("x")]
        var record = TurnRecord(route: "")
        record.error = "x"
        record.marks[TurnClock.executed.rawValue] = 12
        let events: [SessionEvent] = [
            .partial("x"), .heard("x"), .skipped("x"), .denied(.type(element: 1, text: "x"), "x"), .spoke("x"), .replyPartial("x"), .aside("x", done: true),
            .aside("x", done: false), .aside("", done: true), .failed("x"), .finished(record), .ignoredSpeech("x"), .escapePressed, .killSwitch,
            .instructionQueued("x"), .guidancePoint(point: .zero, note: ""), .guidancePoint(point: .zero, note: "x"), .guidanceCleared,
            .guidanceWaiting(true), .guidanceWaiting(false), .actionTarget(label: nil, role: nil), .actionTarget(label: nil, role: "AXImage"),
            .actionTarget(label: "x", role: nil), .drawings(ScreenDrawing()), .willPerform(.press(1), frame: nil), .performed(.press(1), .ok),
            .performed(.press(1), .staleTarget), .performed(.press(1), .failed("x")),
        ] + states.map(SessionEvent.state) + statuses.map(SessionEvent.continuousListening) + voices.map(SessionEvent.voice) + routes.map(SessionEvent.routed)
        return events.flatMap { event in [ExecutionMode.dryRun, .act].map { SessionEventText.line(for: event, mode: $0, target: ("x", "AXButton")) } }
    }

    private static let roles = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXMenuItem", "AXTextField", "AXStaticText", "AXImage", "AXTab", "AXSlider", "AXDisclosureTriangle",
        "AXCell", "AXRow", "AXGroup", "AXList", "AXTable", "AXScrollArea", "AXWebArea", "AXToolbar", "AXTabGroup", "AXWindow", "AXFoo",
    ]

    private static func deeds() -> [String] {
        let nameless = element(1, "AXButton", "", x: 0, y: 0, width: 1, height: 1), named = element(2, "AXButton", "x", x: 0, y: 0, width: 1, height: 1)
        let summaries = actions.flatMap { action in
            [nil, nameless, named].flatMap { target in [nil, named].compactMap { ActionSummary.entry(for: action, target: target, dropTarget: $0)?.line } }
        }
        return actions.flatMap { [ActionWords.describe($0, target: nil), ActionWords.describe($0, target: ActionWords.name(of: nameless), redactingText: true)] }
            + summaries + roles.flatMap { [ClickTarget.roleName($0), ActionWords.indefinite(ClickTarget.roleName($0))] }
    }

    private static func notes() -> [String] {
        let now = Date(timeIntervalSince1970: 1_000)
        func note(_ ending: TurnEnding, ago: TimeInterval, actions: [String] = [], isRequest: Bool = true) -> TurnNote {
            TurnNote(
                utterance: "x", route: "", actions: actions, ending: ending, stoppedByLimit: false, endedAt: now.addingTimeInterval(-ago),
                reply: "x", instructions: ["x"], isRequest: isRequest
            )
        }
        let many = (0..<12).map { _ in ActionSummary.entry(for: .open(app: "Foo"), target: nil)!.line } + ["x"]
        let turns = [note(.done, ago: 90, actions: many), note(.asked("x"), ago: 5, isRequest: false), note(.stopped("x"), ago: 5), note(.failed("x"), ago: 5)]
        let table = UISnapshot(
            appName: "Foo", bundleID: "a.b", windowTitle: "x",
            elements: [element(1, "AXTextField", "x", x: 0, y: 0, width: 1, height: 1, value: "x", focused: true, enabled: false)], takenAt: now
        )
        return [
            TurnMemory.render(turns, brief: 0, now: now), TurnMemory.render(turns, brief: 4, now: now),
            ObservationText.render(table, openApps: ["Bar"]) ?? "", ObservationText.render(table, front: .noWindow) ?? "",
        ]
    }

    private static func prompts() -> [String] {
        func request(_ action: Action, label: String?, role: String?) -> ConfirmationRequest {
            ConfirmationRequest(action: action, targetLabel: label, appName: "Foo", reason: "x", targetFrame: nil, targetRole: role)
        }
        let control = element(1, "AXButton", "", x: 0, y: 0, width: 1, height: 1)
        return [
            TerminalText.confirmationPrompt(request(.type(element: 1, text: "xy"), label: "x", role: "AXTextField")),
            TerminalText.confirmationPrompt(request(.press(1), label: nil, role: nil)),
            TerminalText.confirmationPrompt(PlannerConfirmationText.request(summary: "x", appName: "Foo")),
            TerminalText.confirmationPrompt(PlannerConfirmationText.request(summary: "x", appName: "Foo", control: control)),
            TerminalText.confirmationPrompt(PlannerConfirmationText.request(summary: "x", appName: "Foo", sentRead: .whole)),
            TerminalText.confirmationPrompt(PlannerConfirmationText.request(summary: "x", appName: "Foo", sentText: "y", sentRead: .beginning)),
            TerminalText.confirmationPrompt(PlannerConfirmationText.request(summary: "x", appName: "Foo", sentRead: .nothing)),
            TerminalText.clean("sk-ant-abc"),
        ]
    }

    private static func texts() -> [String] { messages() + reports() + eventLines() + deeds() + notes() + prompts() }

    @Test("no Italian word is left; and the same walk in Italian finds it in most of them")
    func nothingItalian() {
        let english = inEnglish(Self.texts)
        for text in english { #expect(ItalianLeft.found(in: text).isEmpty, "\(text)") }
        let italian = Self.texts()
        #expect(english.count == italian.count)
        // «drag», «link», "x" alone: some lines are the same words, or have no common one.
        let recognised = italian.count { !ItalianLeft.found(in: $0).isEmpty }
        #expect(recognised * 10 > italian.count * 7, "\(recognised) of \(italian.count)")
    }

    @Test("sentences put together from pieces read as English")
    func wholeSentences() {
        inEnglish {
            #expect(Messages.guidanceRunCap(seconds: 60) == "Guide: that’s 1 minute, so I’m stopping here. Say “continue” to go on.")
            #expect(Messages.teachingCap(seconds: 600) == "That’s 10 minutes, so I’m stopping here. Say “continue” to go on.")
            #expect(Messages.plannerEndedEarly("x", performed: 1, resumable: true) == "x 1 action done. Say “continue” to go on.")
            #expect(ActionWords.describe(.pointerClick(x: 1, y: 1, button: .left, count: 2, modifiers: [.cmd]), target: "“Save”") == "double-click “Save” while holding ⌘")
            #expect(ActionWords.name(label: nil, role: "AXImage") == "an image")
            #expect(ActionWords.name(label: nil, role: "AXFoo") == nil)
            #expect(ActionWords.describe(.scroll(.down, amount: 3), target: nil) == "scroll down by 3")
            let click = SessionEvent.willPerform(.press(3), frame: nil)
            #expect(SessionEventText.line(for: click, mode: .dryRun, target: ("Save", "AXButton")) == "would do (Guide): click “Save”")
            #expect(JournalReport.aggregate([]).rendered(days: 1).first == "Journal of the last day: 0 turns, total cost $0.0000")
        }
    }

    // MARK: - Recognised by their text, in both languages

    @Test("a turn's ending is told apart whichever language its reason was written in", arguments: AppLanguage.allCases)
    func reasons(written: AppLanguage) {
        let reasons = AppLanguage.$forced.withValue(written) {
            [Messages.pausedByVoice, Messages.suspendedByUser, Messages.guidanceEndedByEscape, Messages.teachingEndedByEscape, Messages.changedByOwner]
        }
        for read in AppLanguage.allCases {
            AppLanguage.$forced.withValue(read) {
                let known = [
                    Messages.says(reasons[0], Messages.pausedByVoice), Messages.says(reasons[1], Messages.suspendedByUser),
                    Messages.says(reasons[2], Messages.guidanceEndedByEscape), Messages.says(reasons[3], Messages.teachingEndedByEscape),
                    Messages.says(reasons[4], Messages.changedByOwner),
                ]
                #expect(known.allSatisfy { $0 })
                #expect(!Messages.says(reasons[0], Messages.changedByOwner) && !Messages.says(nil, Messages.changedByOwner))
            }
        }
    }

    @Test("the journal counts an ignored sentence under the same code in both languages")
    func ignoredCodes() {
        let codes: [(String, () -> String)] = [
            ("notSure", { Messages.ignoredNotSure }), ("busy", { Messages.ignoredWhileRunning }), ("overtaken", { Messages.ignoredTurnOver }),
            ("overtaken", { Messages.ignoredOvertaken }), ("rateLimited", { Messages.ignoredRateLimited }), ("queueFull", { Messages.ignoredQueueFull }),
            ("confirmation", { Messages.ignoredDuringConfirmation }), ("locked", { Messages.ignoredLocked }), ("dictation", { Messages.ignoredAfterDictation }),
            ("tooShort", { Messages.ignored(.tooShort) }), ("approvalLike", { Messages.ignored(.approvalLike) }),
        ]
        for (code, reason) in codes {
            #expect(Messages.ignoredCode(reason()) == code)
            #expect(Messages.ignoredCode(inEnglish(reason)) == code)
            #expect(inEnglish { Messages.ignoredCode(reason()) } == code)
            let english = inEnglish(reason)
            #expect(inEnglish { Messages.ignoredCode(english) } == code)
        }
        #expect(Messages.ignoredCode("x") == "other")
    }

    @Test("the planner's approval is known as such, and shown whole, after a change of language", arguments: AppLanguage.allCases)
    func plannerApproval(written: AppLanguage) {
        let request = AppLanguage.$forced.withValue(written) { PlannerConfirmationText.request(summary: "Foo", appName: "Bar") }
        for read in AppLanguage.allCases { #expect(AppLanguage.$forced.withValue(read) { PlannerConfirmationText.summary(in: request) } == "Foo") }
    }

    @Test("an app opened before a change of language is still named in the turns told in brief")
    func openedApps() {
        let line = inEnglish { ActionSummary.entry(for: .open(app: "Foo"), target: nil)!.line }
        let now = Date(timeIntervalSince1970: 1_000)
        let note = TurnNote(utterance: "x", route: "", actions: [line, "x"], ending: .done, stoppedByLimit: false, endedAt: now)
        #expect(line == "opened app Foo")
        #expect(TurnMemory.render([note], brief: 1, now: now).contains("azioni: opened app Foo; …(1 altre)"))
    }
}

@Suite("English: what the owner is told to say is understood")
struct EnglishSpokenAdviceTests {
    @Test("“continue” picks the task up again")
    func goOn() {
        #expect(inEnglish { Messages.pausedByVoice }.contains("“continue”"))
        #expect(TurnMemory.isContinuation("continue") && TurnMemory.isContinuation("Continue."))
    }

    @Test("“keep drawing” resumes the board")
    func board() {
        #expect(inEnglish { Messages.boardSettingsChanged }.contains("“keep drawing”"))
        #expect(BoardPhrases.command("keep drawing", drawing: false) == .resume)
    }
}
