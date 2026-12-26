// What a background task left to look at: the files it wrote in the folder made for it, or the new ones of its plan in the owner's. Found on the
// disk, never taken from what the model says; and how the Mac shows them, which never starts anything.
import AppKit

public struct TaskFiles: Equatable, Sendable {
    public let folder: URL
    /// By their path in the folder, in order.
    public let names: [String]

    private static let most = 200

    /// Everything in `folder`, made for the task and empty before it.
    public init(writtenIn folder: URL) {
        self.folder = folder
        let inside = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(Self.keys), options: [.skipsHiddenFiles, .skipsPackageDescendants, .producesRelativePathURLs])
        var names: [String] = []
        while names.count < Self.most, let url = inside?.nextObject() as? URL {
            if Self.isPlainFile(url) { names.append(url.relativePath) }
        }
        self.names = names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    public init(_ record: FolderRecord) {
        folder = record.folder
        names = record.written
    }

    /// Nil when it is no longer there, or something else has taken its place.
    public func url(of name: String) -> URL? {
        let url = folder.appendingPathComponent(name)
        return Self.isPlainFile(url) ? url : nil
    }

    private static let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]

    private static func isPlainFile(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: keys)
        return values?.isRegularFile == true && values?.isSymbolicLink != true
    }

    // MARK: - Shown

    /// With the app the owner opens such files with. Which files may be opened is `SafetyGate`'s to say.
    public static func open(_ file: URL) -> Bool { NSWorkspace.shared.open(file) }

    /// In the Finder: `file` selected, or what `folder` holds. The Finder never opens it, whatever it is.
    public static func show(_ file: URL?, in folder: URL) -> Bool {
        NSWorkspace.shared.selectFile(file?.path, inFileViewerRootedAtPath: folder.path)
    }
}
