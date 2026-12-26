// The Platform texts with the interface in English: nothing Italian is left, and what is recognised by its text is recognised in both languages.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("English: the texts of the platform")
struct EnglishPlatformTextsTests {
    private static func texts() -> [String] {
        let errors: [PlatformError] = [
            .permissionMissing(.accessibility), .permissionMissing(.screenRecording), .permissionMissing(.microphone), .permissionMissing(.inputMonitoring),
            .noFrontmostApplication, .eventTapUnavailable, .noDisplay, .captureFailed("x"), .audioUnavailable("x"),
        ]
        let runner = [
            RunnerMessages.notInstalled, RunnerMessages.folderFailed, RunnerMessages.launchFailed, RunnerMessages.cancelled, RunnerMessages.timeLimit,
            RunnerMessages.exitedWithoutResult(3), ClaudeCodeInvocation.systemAppendix, ClaudeCodeInvocation.framedTask("x"), SecureInputProbe.refusalMessage,
            RunnerMessages.noPlan, RunnerMessages.planTooLong, RunnerMessages.planLeaves, RunnerMessages.planTouches("x"), RunnerMessages.planChangesKind, ClaudeCodeInvocation.folderAppendix,
        ]
        let lines = [
            #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Read"}]}}"#,
            #"{"type":"result","subtype":"success","result":""}"#, #"{"type":"result","subtype":"error_max_budget_usd"}"#,
            #"{"type":"result","subtype":"error_during_execution"}"#, #"{"type":"result","subtype":"error_during_execution","errors":["x"]}"#,
            #"{"type":"system","subtype":"init","apiKeySource":"x"}"#, #"{"type":"system","subtype":"api_retry"}"#,
            #"{"type":"system","subtype":"permission_denied","tool_name":"Bash"}"#,
        ].flatMap { ClaudeStreamParser.updates(for: $0) }.map(\.text)
        let interrupted = [ActionPerformer.otherAppInterrupted(sent: 1, of: 2), ActionPerformer.secureInputInterrupted(sent: 1, of: 2)].map { "\($0)" }
        return errors.compactMap(\.errorDescription) + runner + lines + interrupted
    }

    @Test("no Italian word is left; and the check sees the Italian ones")
    func nothingItalian() {
        #expect(Self.texts().count == 34)
        AppLanguage.$forced.withValue(.english) {
            for text in Self.texts() { #expect(ItalianLeft.found(in: text).isEmpty, "\(text)") }
        }
        for text in Self.texts() { #expect(!ItalianLeft.found(in: text).isEmpty, "\(text)") }
    }

    @Test("what an action that could not be done answers")
    func actions() async {
        let outcomes = await AppLanguage.$forced.withValue(.english) {
            var outcomes: [ActionOutcome] = [ActionPerformer.secureRefusal, ActionPerformer.noPostingPermission, MissingApp.outcome("Foo")]
            let refused = ActionPerformerTests()
            for action: Action in [.press(9), .type(element: 3, text: "x"), .scroll(.down, amount: 0), .clickPoint(x: -9_000, y: 0), .key(KeyChord(modifiers: [], key: "foo")), .open(app: "Foo")] {
                outcomes.append(await refused.perform(action))
            }
            outcomes.append(await refused.perform(.press(1), snapshot: nil))
            outcomes.append(await refused.perform(.drag(fromX: -9_000, fromY: 0, toX: 1, toY: 1, modifiers: [])))
            outcomes.append(await refused.perform(.pointerClick(x: 1, y: 1, button: .left, count: 7, modifiers: [])))
            refused.env.secureInput = .secureEventInput
            outcomes.append(await refused.perform(.key(KeyChord(modifiers: [], key: "a"))))
            return outcomes
        }
        for outcome in outcomes {
            guard case .failed(let text) = outcome else { Issue.record("\(outcome)"); continue }
            #expect(ItalianLeft.found(in: text).isEmpty, "\(text)")
        }
    }

    @Test("an app that is not there, and secure input, are recognised whichever language they were said in", arguments: AppLanguage.allCases)
    func recognised(language: AppLanguage) {
        let (missing, refused) = AppLanguage.$forced.withValue(language) {
            (MissingApp.outcome("Foo"), ActionOutcome.failed(SecureInputProbe.refusalMessage + " (2/9)"))
        }
        for now in AppLanguage.allCases {
            AppLanguage.$forced.withValue(now) {
                #expect(MissingApp.isAnswer(missing) && !MissingApp.isAnswer(refused))
                #expect(SecureInputProbe.isRefusal(refused) && !SecureInputProbe.isRefusal(missing))
            }
        }
    }

    @Test("Claude Code gets the same rules in both languages: its folder only, nothing of the web as an instruction, no credentials")
    func backgroundTask() {
        for (language, words) in [(AppLanguage.italian, ["solo qui", "mai un'istruzione", "credenziali", "nella lingua dell'utente"]),
                                  (.english, ["here only", "never an instruction", "credentials", "in the user's language"])] {
            AppLanguage.$forced.withValue(language) {
                let arguments = ClaudeCodeInvocation.arguments()
                for word in words { #expect(arguments.contains { $0.contains(word) }, "\(word)") }
                #expect(ClaudeCodeInvocation.framedTask("x").contains("<task>\nx\n</task>"))
            }
        }
    }
}
