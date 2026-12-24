import OnlySkyContract

/// The answer to an `open` when no installed or running app has that name (`AppResolver`): nothing was done.
public enum MissingApp {
    private static let message = "app non trovata: "

    public static func outcome(_ app: String) -> ActionOutcome { .failed(message + app) }

    /// Whether `outcome` is that answer.
    public static func isAnswer(_ outcome: ActionOutcome) -> Bool {
        guard case .failed(let text) = outcome else { return false }
        return text.hasPrefix(message)
    }
}
