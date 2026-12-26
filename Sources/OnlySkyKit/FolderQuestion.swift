// OnlySkyKit — the question before a background task works in a folder of the owner's (`SafetyGate.decideWork`): the same panel as an action's
// confirmation, answered with a click only.
import OnlySkyContract
import OnlySkyCore

public enum FolderQuestion {
    /// Which folder, and what the click allows there, when `request` is this question; nil for the others.
    public static func parts(in request: ConfirmationRequest) -> (title: String, terms: String)? {
        guard case .say(let text) = request.action else { return nil }
        let parts = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let (names, leaving) = (parts[0], parts.count > 1 ? parts[1] : "")
        // In whichever language it was asked: the interface's may have changed since.
        let asked = AppLanguage.allCases.flatMap { language in
            AppLanguage.$forced.withValue(language) {
                [false, true].map { several in
                    (title: SafetyGate.folderWorkTitle(names, leaving: leaving, several: several), terms: SafetyGate.folderWorkTerms(several: several, once: !leaving.isEmpty))
                }
            }
        }
        return asked.first { "\($0.title) \($0.terms)" == request.reason }
    }

    /// `leaving`: the names of what is to be left alone there, on a line of their own.
    static func request(_ folders: [NamedFolder], leaving: [String] = [], reason: String) -> ConfirmationRequest {
        let words = [SafetyGate.folderNames(folders), SafetyGate.leftAlone(leaving)].filter { !$0.isEmpty }.joined(separator: "\n")
        return ConfirmationRequest(action: .say(words), targetLabel: nil, appName: "OnlySky", reason: reason)
    }
}
