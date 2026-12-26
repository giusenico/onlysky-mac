// OnlySkyCore — whether two pieces of written text want a space between them: two «scrivi …» in a row, the sentences of a dictation.
import Foundation

public enum TextJoin {
    /// `last`: what the text before ends with. Nothing more is needed: the text itself is the owner's, and is not kept.
    public static func needsSpace(after last: Character, before next: String) -> Bool {
        guard let first = next.first, !first.isWhitespace, !last.isWhitespace else { return false }
        return !opening.contains(last) && !closing.contains(first)
    }

    private static let opening = Set<Character>("([{«“‘'’/")
    private static let closing = Set<Character>(".,;:!?…)]}»”’'%")
}
