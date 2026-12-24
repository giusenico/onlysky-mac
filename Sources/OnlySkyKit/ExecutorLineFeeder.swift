// OnlySkyKit — turns what the executor stream yields into parsed actions.
import Foundation
import OnlySkyContract
import OnlySkyCore

/// The contract's `ActionLineStreaming` yields complete lines (`HaikuExecutor` yields each one trimmed,
/// without its newline). So every element is exactly one line: elements are never joined, and a line
/// break inside an element does not split it (such an element is one line that does not parse, and is
/// skipped). A cut stream therefore can never produce `press #1` out of `press #12`.
/// Lines still go through `ActionLineStream`; `finishCleanly()` is called only on a clean end and has
/// nothing left to flush.
struct ExecutorLineFeeder {
    private var lines = ActionLineStream()

    mutating func feed(_ element: String) -> [Result<Action, ActionParseError>] {
        let oneLine = String(element.unicodeScalars.map { scalar -> Character in
            scalar == "\n" || scalar == "\r" ? " " : Character(scalar)
        })
        return lines.feed(oneLine + "\n")
    }

    mutating func finishCleanly() -> [Result<Action, ActionParseError>] {
        lines.finish()
    }
}
