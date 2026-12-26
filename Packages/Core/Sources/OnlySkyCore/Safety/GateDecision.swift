// OnlySkyCore — the safety profile and gate decisions with stable reason codes.
import Foundation

/// How readily the gate asks for confirmation. Deny rules are the same in both.
public enum SafetyProfile: String, Sendable, CaseIterable {
    /// Confirms only consequential or hard-to-undo actions: strong words (pay, buy, send, delete, install,
    /// sign out, allow, accept terms…) on the target or its nearest container, sending mail and messages,
    /// sensitive apps, terminals and launchers, destructive shortcuts, target mismatches, mixed-script labels,
    /// unusual addresses, suspicious `open` arguments. The decider is asked only when a caution word is on the
    /// target, its nearest container or in the typed text.
    case relaxed
    /// Every rule of the gate (the behaviour before profiles existed).
    case strict

    /// The decider risk at or above which an action needs confirmation, unless the policy sets one: 0.6 strict,
    /// 0.85 relaxed.
    public var riskThreshold: Double { self == .strict ? 0.6 : 0.85 }
}

/// Short stable codes for every confirm and deny reason, for the journal (the text may change, and follows the language).
public enum GateReasonCode: String, Sendable, CaseIterable {
    case excludedApp = "excluded_app", deniedCommand = "denied_command", typedTextTooLong = "typed_text_too_long"
    case secureFieldTyping = "secure_field_typing", secureFieldKey = "secure_field_key", deniedLabel = "denied_label"
    case deniedContainerLabel = "denied_container_label", deniedLauncherCommand = "denied_launcher_command"
    case deniedChord = "denied_chord", suspiciousOpen = "suspicious_open", launcherCommand = "launcher_command"
    case addressConfusable = "address_confusable", addressLongParameters = "address_long_parameters"
    case addressUnspoken = "address_unspoken", targetMismatch = "target_mismatch", sensitiveApp = "sensitive_app"
    case terminal, shortcut, paste, mailSend = "mail_send", messageSend = "message_send"
    case messageLineBreak = "message_line_break", unknownField = "unknown_field", focusNotText = "focus_not_text"
    case targetNotText = "target_not_text", activationWithoutFocus = "activation_without_focus"
    case targetNotFound = "target_not_found", unlabeledElement = "unlabeled_element", mixedScripts = "mixed_scripts"
    case sensitiveWord = "sensitive_word", sensitiveContainerWord = "sensitive_container_word", windowText = "window_text"
    case deciderRisk = "decider_risk", deciderUnavailable = "decider_unavailable", deciderTimeout = "decider_timeout"
    case deciderInterrupted = "decider_interrupted", coordinateClickWithoutDecider = "coordinate_click_without_decider"
    case dropOnTrash = "drop_on_trash", dropUpload = "drop_upload", dragUnidentifiedEnd = "drag_unidentified_end"
    case dropTargetMissing = "drop_target_missing", alternateClick = "alternate_click", invalidClickCount = "invalid_click_count"
    case openExecutable = "open_executable", fileUpload = "file_upload", deleteAll = "delete_all", heldKey = "held_key"
    case folderWork = "folder_work", screenShown = "screen_shown"
}

/// A verdict with the code of its reason: `SafetyGate.decide` returns it; `evaluate` returns only `verdict`, so
/// `case confirm(String)` consumers are unchanged.
public struct GateDecision: Equatable, Sendable {
    public let verdict: GateVerdict
    /// nil for `.allow`.
    public let code: GateReasonCode?
    /// `code`'s raw value ("mail_send", "decider_timeout"…), "" for `.allow`.
    public var reasonCode: String { code?.rawValue ?? "" }
    public init(verdict: GateVerdict, code: GateReasonCode?) {
        self.verdict = verdict
        self.code = code
    }
}

extension GateDecision {
    static let allow = GateDecision(verdict: .allow, code: nil)

    static func confirm(_ code: GateReasonCode, _ reason: String) -> GateDecision {
        GateDecision(verdict: .confirm(reason), code: code)
    }

    static func deny(_ code: GateReasonCode, _ reason: String) -> GateDecision {
        GateDecision(verdict: .deny(reason), code: code)
    }
}
