// A task in a folder of the owner's: how Claude Code is started there, and the plan it answers with.
import Foundation
import Testing
@testable import OnlySkyPlatform

@Suite("A task in a folder: Claude Code only looks, and answers with a plan")
struct FolderTaskTests {
    private static func pair(_ flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    @Test("it can read, never write, search the web or run anything")
    func arguments() throws {
        let arguments = ClaudeCodeInvocation.folderArguments()
        #expect(Self.pair("--tools", in: arguments) == "Read,Glob,Grep")
        #expect(!arguments.contains("--allowedTools"))
        for flag in ["--dangerously-skip-permissions", "--permission-mode", "--add-dir", "--mcp-config", "--bare"] { #expect(!arguments.contains(flag)) }
        // A CLAUDE.md in the folder is one of its files, not instructions.
        #expect(arguments.contains("--safe-mode"))
        #expect(arguments.suffix(2) == ["--append-system-prompt", ClaudeCodeInvocation.folderAppendix])
    }

    @Test("everything else is as for any other task")
    func same() {
        let changed: Set<String> = ["--tools", "--allowedTools", "--append-system-prompt", "--json-schema"]
        func others(_ arguments: [String]) -> [String] {
            var rest: [String] = []
            var index = 0
            while index < arguments.count {
                if changed.contains(arguments[index]) { index += 2; continue }
                rest.append(arguments[index])
                index += 1
            }
            return rest
        }
        #expect(others(ClaudeCodeInvocation.folderArguments(maxBudgetUSD: 3)) == others(ClaudeCodeInvocation.arguments(maxBudgetUSD: 3)))
    }

    @Test("the schema is valid JSON with the bounds of a plan")
    func schema() throws {
        let text = try #require(Self.pair("--json-schema", in: ClaudeCodeInvocation.folderArguments()))
        let schema = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        #expect(schema["required"] as? [String] == ["moves", "newFiles", "summary"])
        let properties = try #require(schema["properties"] as? [String: [String: Any]])
        #expect(properties["moves"]?["maxItems"] as? Int == FolderPlan.maxMoves)
        #expect(properties["newFiles"]?["maxItems"] as? Int == FolderPlan.maxNewFiles)
    }

    // MARK: - The run

    @Test("it runs in that folder, not in one of its own, and ends with the plan")
    func run() async throws {
        let root = makeTasksRoot()
        defer { removeTasksRoot(root) }
        let folder = root.deletingLastPathComponent().appendingPathComponent("Download", isDirectory: true)
        let launcher = FakeLauncher(ProcessScript(lines: [
            StreamLine.initEvent, StreamLine.assistantToolUse("Glob"), StreamLine.assistantToolUse("StructuredOutput"),
            StreamLine.plan(#"{"moves":[{"from":"a.pdf","to":"PDF/a.pdf"}],"newFiles":[{"path":"indice.txt","text":"a"}],"summary":"Divisi per tipo."}"#),
        ]))
        let updates = await collectUpdates(makeRunner(launcher, tasksRoot: root).run(task: "riordina", in: folder))
        let request = try #require(launcher.requests.first)
        #expect(request.workingDirectory == folder)
        #expect(request.arguments == ClaudeCodeInvocation.folderArguments())
        #expect(request.standardInput == ClaudeCodeInvocation.standardInput(task: "riordina"))
        #expect(!FileManager.default.fileExists(atPath: root.path))
        let plan = FolderPlan(moves: [.init(from: "a.pdf", to: "PDF/a.pdf")], newFiles: [.init(path: "indice.txt", text: "a")], summary: "Divisi per tipo.")
        // Claude Code's own tool for the answer is not shown as work.
        #expect(updates == [
            .init(kind: .started, text: folder.path), .init(kind: .progress, text: "Uso lo strumento Glob"), .init(kind: .finished, text: "Divisi per tipo.", plan: plan),
        ])
    }

    @Test("without a plan the task failed, whatever the text says", arguments: [
        StreamLine.success("Ho spostato tutto."), StreamLine.plan("null"), StreamLine.plan(#""rm -rf""#), StreamLine.plan(#"{"moves":[]}"#), StreamLine.plan(#"{"moves":[{"from":"a"}],"newFiles":[],"summary":""}"#),
        StreamLine.plan(#"{"moves":[{"from":1,"to":"b"}],"newFiles":[],"summary":"x"}"#), StreamLine.plan(#"{"moves":"a","newFiles":[],"summary":"x"}"#),
        StreamLine.errorResult("error_max_structured_output_retries", errors: ["no"]), StreamLine.successWithError("Not logged in"),
    ])
    func noPlan(_ line: String) throws {
        let update = try #require(ClaudeStreamParser.updates(for: line, wantsPlan: true).first)
        #expect(update.kind == .failed && update.plan == nil)
    }

    @Test("more than a plan may hold is refused whole")
    func huge() throws {
        func parse(_ moves: Int, _ files: Int, text: String = "x") throws -> BackgroundTaskUpdate {
            let object: [String: Any] = [
                "moves": (0..<moves).map { ["from": "\($0).txt", "to": "a/\($0).txt"] }, "newFiles": (0..<files).map { ["path": "\($0).txt", "text": text] }, "summary": "x",
            ]
            let json = String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
            return try #require(ClaudeStreamParser.updates(for: StreamLine.plan(json), wantsPlan: true).first)
        }
        #expect(try parse(FolderPlan.maxMoves, FolderPlan.maxNewFiles).kind == .finished)
        #expect(try parse(FolderPlan.maxMoves + 1, 0).kind == .failed)
        #expect(try parse(0, FolderPlan.maxNewFiles + 1).kind == .failed)
        #expect(try parse(0, 1, text: String(repeating: "a", count: FolderPlan.maxTextLength + 1)).kind == .failed)
    }

    @Test("an ordinary task never carries a plan")
    func ordinary() {
        let updates = ClaudeStreamParser.updates(for: StreamLine.plan(#"{"moves":[],"newFiles":[],"summary":"x"}"#))
        #expect(updates.map(\.plan) == [nil])
    }
}
