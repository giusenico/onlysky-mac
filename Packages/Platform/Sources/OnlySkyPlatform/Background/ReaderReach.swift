// What a background task can open: its working folder. A bare `Read` among the approved tools approves every path on the Mac (~/.ssh, the browsers'
// profiles, OnlySky's own journal), so none is approved by name. Three limits, each enough by itself (https://code.claude.com/docs/en/permissions,
// .../settings-reference, .../cli-reference, .../headless, December 2026):
// - reading in the working folder needs no approval; outside it does, and `--permission-prompts none` refuses it;
// - `--restricted` "Confines built-in file tools to the working directories and some of Claude Code's own files", and the two `block…` settings do the
//   same in every permission mode, whatever is approved. The one on reading is older (2.1.257) than `--permission-prompts` (2.1.259), so every version
//   that takes our arguments has it; the one on writing came with 2.1.314;
// - what is secret is refused by its path: a refusal wins over any approval, and holds for the file a link leads to. `Read(path)` is the rule for
//   Glob and Grep as well ("`Glob(path)` and `Grep(path)` rules don't match"). It also closes "Claude Code's own files", all in ~/.claude.
// `--settings` is the one settings source `--restricted` still loads.
import Foundation
import OnlySkyContract

enum ReaderReach {
    /// `~/.*`: everything hidden in the home folder (.ssh, .aws, .claude, .netrc, the shell's history). None may cover OnlySky's `tasks` folder: a refusal
    /// to read is one to write too.
    static let denied = ["~/.*"] + [
        "Keychains", "Safari", "Cookies", "Mail", "Messages", "Containers", "Group Containers",
        "Application Support/Google", "Application Support/Firefox", "Application Support/BraveSoftware", "Application Support/Microsoft Edge", "Application Support/Arc",
        "Application Support/OnlySky/journal", "Application Support/OnlySky/usage",
    ].map { "~/Library/\($0)/**" } + ["~/Library/Application Support/OnlySky/voice.json"]

    static func settings(leaving exceptions: FolderExceptions = .none) -> String {
        let rules = (denied + refused(exceptions)).map { "\"Read(\($0))\"" }.joined(separator: ",")
        return "{\"permissions\":{\"blockReadsOutsideWorkingDirectories\":true,\"blockWritesOutsideWorkingDirectories\":true,\"deny\":[\(rules)]}}"
    }

    /// What the owner wants left alone in the working folder, as gitignore patterns ("A pattern that matches a directory also matches the files under
    /// it"). A sign that means something there, or in JSON, is any one character: `?`. A name is given in both ways its accents can be written.
    private static func refused(_ exceptions: FolderExceptions) -> [String] {
        let paths = exceptions.paths.flatMap { path -> [String] in
            let name = path.joined(separator: "/")
            let written = Set([name.precomposedStringWithCanonicalMapping, name.decomposedStringWithCanonicalMapping].map { Array($0.unicodeScalars) })
            return written.map { "./" + String(String.UnicodeScalarView($0.map(plain))) }.sorted().flatMap { [$0, "\($0)/**"] }
        }
        return paths + exceptions.endings.sorted().flatMap { ["./**/*.\($0)", "./**/*.\($0.uppercased())"] }
    }

    private static func plain(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        "*?[]!\\\"#".unicodeScalars.contains(scalar) || scalar.value < 0x20 ? "?" : scalar
    }
}
