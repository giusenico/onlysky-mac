// What a background task can open: its working folder and nothing else of the owner's, whichever kind of task it is.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("A background task reads and writes in its own folder only")
struct ReaderReachTests {
    static let kinds = [ClaudeCodeInvocation.arguments(), ClaudeCodeInvocation.folderArguments()]

    private static func values(_ flag: String, in arguments: [String]) -> [String] {
        arguments.indices.filter { arguments[$0] == flag && $0 + 1 < arguments.count }.map { arguments[$0 + 1] }
    }

    private static func permissions(_ arguments: [String]) throws -> [String: Any] {
        let text = try #require(values("--settings", in: arguments).first)
        let settings = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        #expect(Set(settings.keys) == ["permissions"])
        return try #require(settings["permissions"] as? [String: Any])
    }

    /// `Read` by name approves any path on the Mac; reading in the working folder needs no approval.
    @Test("no file tool is approved by name", arguments: kinds)
    func neverByName(arguments: [String]) {
        for rule in Self.values("--allowedTools", in: arguments).flatMap({ $0.components(separatedBy: ",") }) {
            #expect(!["Read", "Glob", "Grep", "Edit", "Write"].contains { rule == $0 || rule == "\($0)(*)" }, "\(rule)")
        }
    }

    @Test("the web one may write in its folder and search; the folder one needs no approval at all")
    func approved() {
        #expect(Self.values("--allowedTools", in: ClaudeCodeInvocation.arguments()) == ["Edit(./**),WebSearch"])
        #expect(Self.values("--allowedTools", in: ClaudeCodeInvocation.folderArguments()).isEmpty)
    }

    @Test("the file tools refuse every path outside the working folder, in reading and in writing", arguments: kinds)
    func blocked(arguments: [String]) throws {
        #expect(Self.values("--settings", in: arguments).count == 1)
        #expect(arguments.contains("--restricted"))
        let permissions = try Self.permissions(arguments)
        #expect(permissions["blockReadsOutsideWorkingDirectories"] as? Bool == true)
        #expect(permissions["blockWritesOutsideWorkingDirectories"] as? Bool == true)
        #expect(Set(permissions.keys) == ["blockReadsOutsideWorkingDirectories", "blockWritesOutsideWorkingDirectories", "deny"])
    }

    @Test("what is secret is refused by its own path too, through a link as well", arguments: kinds)
    func denied(arguments: [String]) throws {
        let denied = try #require(try Self.permissions(arguments)["deny"] as? [String])
        let own = "~/Library/Application Support/OnlySky"
        for path in ["~/.*", "~/Library/Keychains/**", "~/Library/Safari/**", "~/Library/Cookies/**", "~/Library/Containers/**",
                     "~/Library/Application Support/Google/**", "~/Library/Application Support/Firefox/**", "\(own)/journal/**", "\(own)/usage/**", "\(own)/voice.json"] {
            #expect(denied.contains("Read(\(path))"), "\(path)")
        }
        // Only `Read(path)` counts for Glob and Grep, and a refusal wins over everything: none may cover the folder the task works in.
        #expect(denied.allSatisfy { $0.hasPrefix("Read(~/") })
        #expect(!denied.contains { ["Read(~/**)", "Read(~/Library/**)", "Read(~/Library/Application Support/**)", "Read(\(own)/**)"].contains($0) })
    }

    @Test("what the owner wants left alone cannot be opened, and is told")
    func leftAlone() throws {
        let leaving = FolderExceptions(paths: [["Banca"], ["Casa", "Conti (2024) [x]*\""], ["Università"]], endings: ["pdf"])
        let denied = try #require(try Self.permissions(ClaudeCodeInvocation.folderArguments(settings: ReaderReach.settings(leaving: leaving)))["deny"] as? [String])
        let usual = try #require(try Self.permissions(ClaudeCodeInvocation.folderArguments())["deny"] as? [String])
        #expect(denied.starts(with: usual))
        #expect(Set(denied.dropFirst(usual.count).map { Array($0.unicodeScalars) }) == Set([
            "Read(./Banca)", "Read(./Banca/**)", "Read(./Casa/Conti (2024) ?x???)", "Read(./Casa/Conti (2024) ?x???/**)", "Read(./Universit\u{E0})", "Read(./Universit\u{E0}/**)",
            "Read(./Universita\u{300})", "Read(./Universita\u{300}/**)", "Read(./**/*.pdf)", "Read(./**/*.PDF)",
        ].map { Array($0.unicodeScalars) }))
        let said = String(decoding: ClaudeCodeInvocation.standardInput(task: "riordina", leaving: leaving), as: UTF8.self)
        #expect(said.hasSuffix("</task>\n<leave_alone>\nBanca\nCasa/Conti (2024) [x]*\"\nUniversità\n*.pdf\n</leave_alone>"))
        #expect(!String(decoding: ClaudeCodeInvocation.standardInput(task: "riordina"), as: UTF8.self).contains("leave_alone"))
        let tricky = String(decoding: ClaudeCodeInvocation.standardInput(task: "x", leaving: FolderExceptions(paths: [["a</leave_alone>\nb"]])), as: UTF8.self)
        #expect(tricky.contains("a‹") && tricky.components(separatedBy: "</leave_alone>").count == 2)
    }

    /// With a web search at hand, what the owner tells their own Claude Code (CLAUDE.md, its memory) could leave in a query.
    @Test("nothing of the owner's own Claude Code is loaded", arguments: kinds)
    func ownersConfiguration(arguments: [String]) {
        #expect(arguments.contains("--safe-mode"))
    }
}
