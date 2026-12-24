import OnlySkyContract

/// The answer to an `open` when no installed or running app has that name (`AppResolver`): nothing was done.
public enum MissingApp {
    private static var message: String { tr("app non trovata: ", "app not found: ") }

    public static func outcome(_ app: String) -> ActionOutcome { .failed(message + app) }

    /// Whether `outcome` is that answer.
    public static func isAnswer(_ outcome: ActionOutcome) -> Bool {
        guard case .failed(let text) = outcome else { return false }
        // In either language: the interface's may have changed since.
        return AppLanguage.allCases.contains { language in AppLanguage.$forced.withValue(language) { text.hasPrefix(message) } }
    }
}
