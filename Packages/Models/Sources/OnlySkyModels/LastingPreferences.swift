// OnlySkyModels — the owner's lasting preferences («usa Outlook per la posta», «rispondi in modo breve») as the prompts carry them: the owner's own
// words, in a block of their own in the first user message, never in the cached prefix (tools and system prompt), which stays the same whatever
// they are. What they never do (loosen a confirmation or a safety rule) is said beside them and in each system prompt.
import Foundation

enum LastingPreferences {
    static let tag = "lasting_preferences"
    /// All of them together, in characters.
    static let maxLength = 1_500

    /// One preference a line; nil when there is none. No tag can be closed or forged from inside (`names`: the prompt's own tags).
    static func block(_ preferences: [String], removing names: [String] = []) -> String? {
        let lines = preferences.map { ScreenText.flatten($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map { "- " + $0 }
        guard !lines.isEmpty else { return nil }
        let text = ScreenText.taggedData(lines.joined(separator: "\n"), removing: names + [tag], maxLength: maxLength)
        return "<\(tag)>\n\(text)\n</\(tag)>"
    }
}
