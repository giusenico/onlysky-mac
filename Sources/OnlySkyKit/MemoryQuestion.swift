// OnlySkyKit — the question before a voice nobody can vouch for changes what OnlySky remembers for good (`Session+Preferences`): the same panel as an
// action's confirmation, answered with a click only, the lines it is about shown whole.
import OnlySkyContract
import OnlySkyCore

public enum MemoryQuestion {
    public static var remember: String { tr("Vuoi che me lo ricordi sempre?", "Should I always remember this?") }
    public static var forget: String { tr("Vuoi che lo dimentichi?", "Should I forget this?") }

    /// The lines asked about when `request` is this question; nil for the others.
    public static func summary(in request: ConfirmationRequest) -> String? {
        guard Messages.says(request.reason, remember) || Messages.says(request.reason, forget), case .say(let lines) = request.action else { return nil }
        return lines
    }

    static func request(_ lines: [String], toForget: Bool) -> ConfirmationRequest {
        ConfirmationRequest(action: .say(lines.joined(separator: "\n")), targetLabel: nil, appName: "OnlySky", reason: toForget ? forget : remember)
    }
}
