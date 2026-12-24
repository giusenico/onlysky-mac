// Claude Code `--output-format stream-json` lines → background task updates. Message shapes from
// https://code.claude.com/docs/en/headless and the Agent SDK message types (December 2026):
// `system`/`init`, `assistant` (`message.content` blocks, `parent_tool_use_id`), `user`, `result`
// (`subtype` "success" or "error_…", `is_error`, `result`, `errors`), `system`/`api_retry`. The init
// message's `apiKeySource` (Agent SDK `SDKSystemMessage`; values "ANTHROPIC_API_KEY", "apiKeyHelper",
// "/login managed key", or "none" when no API key is used, e.g. a claude.ai login) is surfaced when it
// names an API key. Result subtype `error_max_budget_usd`: `--max-budget-usd` was reached.
// Unknown or malformed lines produce nothing.
import Foundation
import OnlySkyContract

enum ClaudeStreamParser {
    static let maxProgressLength = 140
    static let maxResultLength = 2000
    static let maxErrorLength = 300
    static let maxKeySourceLength = 40

    static func updates(for line: String) -> [BackgroundTaskUpdate] {
        guard let data = line.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let type = object["type"] as? String else { return [] }
        switch type {
        case "assistant": return assistant(object)
        case "result": return result(object).map { [$0] } ?? []
        case "system": return system(object).map { [$0] } ?? []
        default: return []
        }
    }

    private static func assistant(_ object: [String: Any]) -> [BackgroundTaskUpdate] {
        // Messages of subagents carry the id of the tool call that started them: not shown.
        if let parent = object["parent_tool_use_id"], !(parent is NSNull) { return [] }
        guard let message = object["message"] as? [String: Any],
              let content = message["content"] as? [[String: Any]] else { return [] }
        return content.compactMap { block in
            switch block["type"] as? String {
            case "text":
                guard let text = block["text"] as? String else { return nil }
                let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
                let line = TaskText.oneLine(firstLine, maxLength: maxProgressLength)
                return line.isEmpty ? nil : BackgroundTaskUpdate(kind: .progress, text: line)
            case "tool_use":
                guard let name = block["name"] as? String else { return nil }
                return BackgroundTaskUpdate(kind: .progress, text: TaskText.oneLine(tr("Uso lo strumento \(name)",
                    "Using the \(name) tool"), maxLength: maxProgressLength))
            default:
                return nil
            }
        }
    }

    private static func result(_ object: [String: Any]) -> BackgroundTaskUpdate? {
        guard let subtype = object["subtype"] as? String else { return nil }
        let isError = (object["is_error"] as? Bool) ?? false
        if subtype == "success" && !isError {
            let text = TaskText.multiline((object["result"] as? String) ?? "", maxLength: maxResultLength)
            return BackgroundTaskUpdate(kind: .finished, text: text.isEmpty ? tr("Attività completata.", "Task finished.") : text)
        }
        if subtype == "error_max_budget_usd" {
            return BackgroundTaskUpdate(kind: .failed, text: tr("Claude Code si è fermato: raggiunto il limite di spesa dell'attività.",
                "Claude Code stopped: the task reached its spending limit."))
        }
        let details = (object["errors"] as? [String])?.joined(separator: "; ") ?? (object["result"] as? String) ?? ""
        let detail = TaskText.oneLine(details, maxLength: maxErrorLength)
        let text = detail.isEmpty
            ? tr("Claude Code non ha completato l'attività.", "Claude Code didn’t finish the task.")
            : tr("Claude Code non ha completato l'attività: \(detail)", "Claude Code didn’t finish the task: \(detail)")
        return BackgroundTaskUpdate(kind: .failed, text: text)
    }

    private static func system(_ object: [String: Any]) -> BackgroundTaskUpdate? {
        switch object["subtype"] as? String {
        case "init":
            guard let raw = object["apiKeySource"] as? String, raw != "none" else { return nil }
            let source = TaskText.oneLine(raw, maxLength: maxKeySourceLength)
            let text = tr("Attenzione: Claude Code usa una chiave API (\(source)) invece dell'abbonamento: "
                    + "questa attività è fatturata a consumo.",
                "Warning: Claude Code is using an API key (\(source)) instead of your subscription: this task is billed by usage.")
            return BackgroundTaskUpdate(kind: .progress, text: text, apiKeySource: source)
        case "api_retry":
            return BackgroundTaskUpdate(kind: .progress, text: tr("Claude Code ritenta la richiesta…", "Claude Code is retrying the request…"))
        case "permission_denied":
            let tool = (object["tool_name"] as? String).map { " (\($0))" } ?? ""
            return BackgroundTaskUpdate(kind: .progress, text: TaskText.oneLine(tr("Uno strumento è stato bloccato dai permessi\(tool).",
                "A tool was blocked by the permissions\(tool)."), maxLength: maxProgressLength))
        default:
            return nil
        }
    }
}

/// Sanitizing for text that comes from the child: no control characters, nothing shaped like a key,
/// bounded length.
enum TaskText {
    static func oneLine(_ text: String, maxLength: Int) -> String {
        let flat = String(redacted(text).unicodeScalars.map { scalar -> Character in
            CharacterSet.controlCharacters.contains(scalar) || CharacterSet.newlines.contains(scalar) ? " " : Character(scalar)
        })
        let collapsed = flat.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        return truncated(collapsed, maxLength: maxLength)
    }

    static func multiline(_ text: String, maxLength: Int) -> String {
        let cleaned = String(redacted(text).unicodeScalars.filter { scalar in
            scalar == "\n" || scalar == "\t" || !CharacterSet.controlCharacters.contains(scalar)
        }.map(Character.init))
        return truncated(cleaned.trimmingCharacters(in: .whitespacesAndNewlines), maxLength: maxLength)
    }

    private static func redacted(_ text: String) -> String {
        text.replacingOccurrences(of: #"sk-ant-[A-Za-z0-9_\-]+"#, with: "[redacted]", options: .regularExpression)
    }

    private static func truncated(_ text: String, maxLength: Int) -> String {
        text.count > maxLength ? String(text.prefix(maxLength - 1)) + "…" : text
    }
}
