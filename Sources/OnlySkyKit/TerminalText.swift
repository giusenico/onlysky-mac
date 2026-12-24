// OnlySkyKit — text from the screen or a model printed in a terminal (`onlysky run`, `onlysky ax dump`). A
// label is data written by whoever made the page: it must not move the cursor, recolour or rewrite the
// prompt (ANSI escapes), reorder what is shown (bidirectional and other format characters) or carry a key.
// Platform already cleans labels; this is the CLI's own defence in depth.
import Foundation
import OnlySkyContract
import OnlySkyCore

public enum TerminalText {
    /// `text` safe to print: ANSI escape sequences removed, control and format characters replaced by a
    /// space, anything shaped like an Anthropic key redacted, at most `maxLength` characters.
    public static func clean(_ text: String, maxLength: Int = 200) -> String {
        // CSI (ESC [ … final byte) and OSC (ESC ] … BEL or ESC \) sequences, then any other ESC pair.
        var result = text.replacingOccurrences(of: "\u{1B}\\[[0-?]*[ -/]*[@-~]", with: "", options: .regularExpression)
        result = result.replacingOccurrences(of: "\u{1B}\\][^\u{07}\u{1B}]*(\u{07}|\u{1B}\\\\)?", with: "", options: .regularExpression)
        result = result.replacingOccurrences(of: "\u{1B}.?", with: "", options: .regularExpression)
        result = result.replacingOccurrences(of: #"sk-ant-[A-Za-z0-9_\-]+"#, with: "[redatto]", options: .regularExpression)
        result = String(String.UnicodeScalarView(result.unicodeScalars.map { scalar in
            let category = scalar.properties.generalCategory
            let unsafe = category == .control || category == .format || category == .lineSeparator
                || category == .paragraphSeparator || CharacterSet.controlCharacters.contains(scalar)
            return unsafe ? " " : scalar
        }))
        return Messages.clip(result, maxLength)
    }

    /// The longest action printed whole: a `type` of `ActionParser.maxTypeLength` characters, every one
    /// escaped (`\"`), plus the verb, a target and the quotes.
    public static let actionMaxLength = 2 * ActionParser.maxTypeLength + 32

    /// The command-line confirmation prompt: every screen- or model-derived part cleaned. The action is
    /// printed whole (the owner approves what will be typed, not its head), with the character count of a
    /// `type`; labels, the app name and the reason stay clipped.
    public static func confirmationPrompt(_ request: ConfirmationRequest) -> String {
        if let summary = PlannerConfirmationText.summary(in: request) {
            let app = request.appName.isEmpty ? "" : " (\(clean(request.appName, maxLength: 80)))"
            guard PlannerConfirmationText.isBound(request) else {
                return "\(PlannerConfirmationText.heading)\(app): \(clean(summary, maxLength: 300))\nConfermi? [s/N] "
            }
            // The control first (what is approved), then the model's sentence as OnlySky's description.
            let label = request.targetLabel.map { clean($0) } ?? ""
            let control = label.isEmpty ? "un \(ClickTarget.roleName(request.targetRole ?? ""))" : "«\(label)»"
            return "\(PlannerConfirmationText.heading)\(app): \(control) — descrizione di OnlySky: \(clean(summary, maxLength: 300))\nConfermi? [s/N] "
        }
        var action = clean(ActionParser.render(request.action), maxLength: actionMaxLength)
        if case .type(_, let text) = request.action {
            action += " (\(text.count) caratteri)"
        }
        let target = request.targetLabel.map { " su «\(clean($0))»" } ?? ""
        let app = request.appName.isEmpty ? "" : " in \(clean(request.appName, maxLength: 80))"
        return "conferma richiesta: \(action)\(target)\(app) — \(clean(request.reason, maxLength: 300))\nConfermi? [s/N] "
    }

    /// `onlysky ax dump` with an excluded app in front (`policy` plus OnlySky itself): one line instead of
    /// the table, so its labels and values are never printed. Nil when the dump may be shown.
    public static func axDumpRefusal(bundleID: String, policy: SafetyPolicy) -> String? {
        let excluded = policy.offLimitsBundleIDs
        return CaptureGuard.isExcluded(bundleID, by: excluded) ? Messages.excludedApp : nil
    }
}
