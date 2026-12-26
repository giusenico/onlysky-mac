// OnlySkyContract — what the owner wants left alone in a folder they name for a task: «riordina i documenti tranne la cartella Banca e i pdf».
import Foundation

public struct FolderExceptions: Hashable, Sendable {
    public static let none = FolderExceptions()

    /// Files and folders, by their path in the folder, as on the disk. What is inside one is left alone too.
    public var paths: [[String]]
    /// Files of these kinds, by how their names end: «pdf».
    public var endings: Set<String>
    /// The same, as the owner is told: «Banca», «pdf».
    public var names: [String]

    public init(paths: [[String]] = [], endings: Set<String> = [], names: [String] = []) {
        self.paths = paths
        self.endings = endings
        self.names = names
    }

    public var isEmpty: Bool { paths.isEmpty && endings.isEmpty }
}
