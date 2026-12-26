// The texts of this package in English, and what the models are told about the language: nothing Italian is left in what an English owner
// (or the model working for them) reads, and nothing at all changes for an Italian one.
import Foundation
import Testing
import OnlySkyContract
@testable import OnlySkyModels

@Suite("English: the texts of the models' package")
struct EnglishModelTextsTests {
    private static func planner() -> [String] {
        let outcomes = [
            PlannerMessages.cancelled, PlannerMessages.captureFailed, PlannerMessages.twoDenials, PlannerMessages.refusal, PlannerMessages.truncated,
            PlannerMessages.contextFull, PlannerMessages.unexpectedStop, PlannerMessages.paused, PlannerMessages.confirmationStopped, PlannerMessages.unexpected,
            PlannerMessages.screenshotLoop, PlannerMessages.idleTurns, PlannerMessages.stillWaiting, PlannerMessages.guidanceStopped, PlannerMessages.guidanceNoResponse,
        ]
        let results = [
            PlannerMessages.notExecutedUserSpoke, PlannerMessages.waitCut, PlannerMessages.told, PlannerMessages.missingTellText, PlannerMessages.missingQuestion,
            PlannerMessages.appOpened, PlannerMessages.appOpenedWithScreenshot, PlannerMessages.appOpenedNotSeen, PlannerMessages.appNotSeenYet,
            PlannerMessages.confirmationApproved, PlannerMessages.confirmationDropped, PlannerMessages.notExecutedApprovalVoid, PlannerMessages.confirmationDenied,
            PlannerMessages.confirmationTimedOut, PlannerMessages.invalidConfirmation, PlannerMessages.invalidConfirmationTarget,
            PlannerMessages.confirmationTargetOutOfBounds, PlannerMessages.confirmationTargetNeedsScreenshot, PlannerMessages.invalidAppName,
            PlannerMessages.screenshotNotSeenYet, PlannerMessages.zoomFailed, PlannerMessages.noWindowText, PlannerMessages.notInGuideMode, PlannerMessages.pointShown,
            PlannerMessages.invalidPoint, PlannerMessages.pointOutOfBounds, PlannerMessages.userActed, PlannerMessages.userDidNotAct, PlannerMessages.markAfterAction,
            PlannerMessages.approvalGone, PlannerMessages.drawingUnavailable, PlannerMessages.noScreenshotYet, PlannerMessages.staleNotDone, PlannerMessages.screenIsHere,
            PlannerPrompt.emptyReplyNudge, PlannerConversation.prunedPlaceholder,
        ]
        let errors: [ComputerUseMappingError] = [
            .outOfBounds, .unknownKey("Foo"), .invalidInput("scroll"), .textTooLong(max: 2_000), .tooManyLines(max: 30), .textWithControlCharacters, .pathTooShort(minPixels: 10), .tooManyPoints(max: 100),
            .repeatTooLarge(max: 10), .dragTooShort(minPixels: 10), .unsupported("scroll"),
        ]
        return outcomes + results + errors.map(\.message)
    }

    private static func small() -> [String] {
        [ConversationReplyError.timedOut, .refused, .noText].map(\.message) + [BoardDraftError.timedOut, .refused].map(\.message)
    }

    @Test("no Italian word is left in the English texts")
    func nothingItalian() {
        AppLanguage.$forced.withValue(.english) {
            for text in Self.planner() + Self.small() { #expect(ItalianLeft.found(in: text).isEmpty, "\(text)") }
        }
    }

    @Test("the check sees Italian where there is some")
    func checkWorks() {
        for text in Self.planner() + Self.small() { #expect(!ItalianLeft.found(in: text).isEmpty, "\(text)") }
    }

    @Test("a refused drawing says why in English, and what is drawn is counted in English")
    func drawings() {
        let one = ScreenDrawing.Card(title: "Shopping", rows: [.init("Milk")])
        AppLanguage.$forced.withValue(.english) {
            #expect(ScreenDrawing(card: one).summary == "card “Shopping” (1 row)")
            #expect(ScreenDrawing(marks: [.init(.circle(.zero)), .init(.circle(.zero))], card: .init(title: "Shopping")).summary == "2 marks and card “Shopping”")
            let bad: [JSONValue] = [
                ["mode": "swap"], ["mode": "add"], ["mode": "add", "marks": "x"], ["mode": "add", "marks": [["shape": "star"]]],
                ["mode": "add", "card": .object([:])], ["mode": "add", "card": ["title": "x", "rows": [.object([:])]]], ["mode": "add", "card": ["title": "x", "color": "pink"]],
            ]
            for input in bad {
                #expect {
                    _ = try PlannerPrompt.drawingChange(input, geometry: nil)
                } throws: { error in
                    let text = PlannerMessages.invalidDrawing((error as? PlannerDrawingError)?.reason ?? "«»")
                    return ItalianLeft.found(in: text).isEmpty
                }
            }
            for text in [PlannerMessages.drawn(ScreenDrawing()), PlannerMessages.drawn(ScreenDrawing(card: one)), PlannerMessages.tooManyMarks(up: 3)] {
                #expect(ItalianLeft.found(in: text).isEmpty, "\(text)")
            }
        }
        #expect(ScreenDrawing(card: .init(title: "Spesa", rows: [.init("Latte")])).summary == "scheda «Spesa» (1 riga)")
    }

    @Test("the errors of the API, and what the planner is told of an action that failed")
    func errors() {
        AppLanguage.$forced.withValue(.english) {
            let failures: [ClaudeError] = [
                .missingKey, .unauthorized, .rateLimited(retryAfter: 3), .overloaded, .malformedStream, .transport("x"), .http(500),
                .api(status: 400, type: "x", message: ""), .api(status: 400, type: "x", message: "m"),
            ]
            for error in failures {
                guard case .failed(let text) = PlannerMessages.outcome(for: error) else { Issue.record("\(error)"); continue }
                #expect(ItalianLeft.found(in: text).isEmpty, "\(text)")
            }
            for text in [
                PlannerMessages.linesWritten(0, of: 3, returned: false), PlannerMessages.linesWritten(2, of: 3, returned: true), PlannerMessages.linesWritten(2, of: 3, returned: false),
                PlannerMessages.declined("x"), PlannerMessages.actionFailed("x", shown: true), PlannerMessages.staleTarget(shown: true), PlannerMessages.staleTarget(again: true, shown: false),
                PlannerMessages.typingInterrupted("x"),
            ] {
                #expect(ItalianLeft.found(in: text).isEmpty, "\(text)")
            }
        }
    }
}

@Suite("English: what the models are told about the language")
struct InterfaceLanguageTests {
    private static let line = "OnlySky's interface is in English."
    private let goal = "open my mail"

    /// The bodies of the requests that `work` sends with the interface in each language: Italian, then English.
    private func bodies(_ responses: [FakeResponse], _ work: (FakeHTTP) async throws -> Void) async throws -> [[String: Any]] {
        var bodies: [[String: Any]] = []
        for language in [AppLanguage.italian, .english] {
            let http = FakeHTTP(responses)
            try await AppLanguage.$forced.withValue(language) { try await work(http) }
            bodies.append(try bodyJSON(try #require(http.requests.first)))
        }
        return bodies
    }

    private func firstText(_ body: [String: Any]) throws -> String {
        let messages = try #require(body["messages"] as? [[String: Any]])
        return try #require((messages.first?["content"] as? [[String: Any]])?.first?["text"] as? String)
    }

    /// What is cached is the same whatever the interface; the first message says the language, only when it is not Italian.
    private func check(_ bodies: [[String: Any]]) throws {
        for key in ["system", "tools"] { #expect((bodies[0][key] as? NSArray) == (bodies[1][key] as? NSArray), "\(key)") }
        #expect(try !firstText(bodies[0]).contains("interface"))
        #expect(try firstText(bodies[1]).components(separatedBy: Self.line).count == 2)
        let system = try #require((bodies[1]["system"] as? [[String: Any]])?.first?["text"] as? String)
        #expect(!system.contains(Self.line))
    }

    @Test("the planner, in both modes", arguments: [PlannerMode.act, .guide])
    func planner(mode: PlannerMode) async throws {
        try check(try await bodies([PlannerSSE.done()]) { _ = await makePlanner($0).run(goal: goal, host: FakeHost(), mode: mode) })
    }

    @Test("the fast executor, the reply in words and the board's pen")
    func others() async throws {
        try check(try await bodies([.sse(SSE.textResponse(["done\n"]))]) {
            for try await _ in HaikuExecutor(client: makeClient($0)).lines(for: ExecutorTurn(utterance: goal, snapshot: snapshot([]), recentActions: [])) {}
        })
        try check(try await bodies([.sse(SSE.textResponse(["Hi!"]))]) {
            for try await _ in ConversationResponder(client: makeClient($0)).reply(to: "Hi", context: ConversationReplyContext()) {}
        })
        try check(try await bodies([.sse(SSE.textResponse(["none"]))]) {
            for try await _ in BoardDrafter(client: makeClient($0)).lines(for: BoardDraft(diagram: "", heard: "", words: "first the order")) {}
        })
    }

    @Test("a task keeps the language it started with: what was already sent does not change")
    func keptThroughATask() {
        var conversation = AppLanguage.$forced.withValue(.english) { PlannerConversation() }
        for _ in 0...PlannerConversation.maxScreenshots { conversation.appendUser([.image(base64: "x")]) }
        let sent = conversation.render().flatMap(\.content).map { "\($0)" }.joined()
        #expect(sent.contains("[earlier screenshot removed]") && !sent.contains("rimosso"))
    }

    @Test("every prompt says to answer in the language of the last words, and in the interface's when they do not tell it")
    func rule() {
        for prompt in [PlannerPrompt.system, PlannerPrompt.guideSystem] {
            #expect(prompt.contains("in the language of their last words"))
            #expect(prompt.contains("Italian, unless the first message says another"))
            #expect(prompt.contains("in English") && prompt.contains("“only listen to me”"))
        }
        #expect(ConversationResponder.systemPrompt.contains("in the language of what the owner has just said"))
        #expect(ConversationResponder.systemPrompt.contains("Italian, unless the message says another"))
        #expect(boardSystemText.contains("when they speak English, so are the title and every label"))
        #expect(boardSystemText.contains("Italian, unless the message says another"))
    }

    @Test("the summary of a confirmation is asked for in the user's language, by the tool, the prompt and the answer to a bad one")
    func confirmationSummary() throws {
        let tool = try #require(PlannerPrompt.tools.first { $0["name"]?.stringValue == PlannerPrompt.confirmToolName })
        let summary = try #require(tool["input_schema"]?["properties"]?["summary"]?["description"]?.stringValue)
        #expect(summary.contains("in the user's language") && summary.contains("I'm about to") && summary.contains("Sto per"))
        #expect(PlannerPrompt.system.contains("one plain sentence in the user's language") && !PlannerPrompt.system.contains("Italian sentence"))
        #expect(PlannerMessages.invalidConfirmation.contains("nella lingua dell'utente") && !PlannerMessages.invalidConfirmation.contains("italiano"))
    }
}
