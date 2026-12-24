/// An app on this Mac, running or not, with every name it goes by (file name, name shown, name while running).
public struct InstalledApp: Equatable, Sendable {
    public let names: [String]
    public let bundleID: String?

    public init(names: [String], bundleID: String?) {
        self.names = names
        self.bundleID = bundleID
    }

    /// The apps `open "…"` can find. Reads the disk, at most once a minute for the whole process: not for a caller that must not wait.
    public static func all() -> [InstalledApp] {
        ApplicationCatalog.shared.candidates().map { InstalledApp(names: $0.names, bundleID: $0.bundleID) }
    }
}
