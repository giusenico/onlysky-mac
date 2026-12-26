// Where a `NamedFolder` is on this Mac, and the folders inside it. A place that a link has moved to the home folder itself, the Library or out of
// the home folder is no place, and no link inside one is followed: `FolderWork` could not vouch for what is behind it.
import Foundation
import OnlySkyContract

public struct FolderAccess: Sendable {
    private let home: URL
    private let place: @Sendable (NamedFolder.Place) -> URL?

    public init() {
        self.init(home: FileManager.default.homeDirectoryForCurrentUser) {
            FileManager.default.urls(for: $0.directory, in: .userDomainMask).first
        }
    }

    init(home: URL, place: @escaping @Sendable (NamedFolder.Place) -> URL?) {
        self.home = home
        self.place = place
    }

    /// The folders right inside `folder`, in order; nothing hidden, no app, no link. The first time macOS may ask the owner.
    public func names(in folder: NamedFolder) -> [String] { inside(folder, where: Self.isPlainFolder) }

    /// The rest of what is there: files, apps and other packages.
    public func files(in folder: NamedFolder) -> [String] { inside(folder) { !Self.isPlainFolder($0) } }

    private func inside(_ folder: NamedFolder, where isWanted: (URL) -> Bool) -> [String] {
        guard let url = url(of: folder), let inside = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Self.keys, options: .skipsHiddenFiles) else { return [] }
        return inside.filter(isWanted).map(\.lastPathComponent).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Nil when it is not there, or is not what it seems.
    public func url(of folder: NamedFolder) -> URL? {
        guard let home = Self.real(home), let root = place(folder.place).flatMap(Self.real), root.path.hasPrefix(home.path + "/"),
              root != home.appendingPathComponent("Library"), !root.path.hasPrefix(home.path + "/Library/") else { return nil }
        var url = root
        for name in folder.path {
            guard !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else { return nil }
            url.appendPathComponent(name, isDirectory: true)
            guard Self.isPlainFolder(url) else { return nil }
        }
        return url
    }

    private static let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .isHiddenKey]

    private static func isPlainFolder(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return false }
        return values.isDirectory == true && values.isSymbolicLink != true && values.isPackage != true && values.isHidden != true && !FolderPath.isPackage(url.lastPathComponent)
    }

    /// Without links anywhere in it, as `FolderWork` opens it.
    private static func real(_ url: URL) -> URL? {
        guard let path = realpath(url.path, nil) else { return nil }
        defer { free(path) }
        return URL(fileURLWithPath: String(cString: path), isDirectory: true)
    }
}

extension NamedFolder.Place {
    fileprivate var directory: FileManager.SearchPathDirectory {
        switch self {
        case .downloads: .downloadsDirectory
        case .desktop: .desktopDirectory
        case .documents: .documentDirectory
        case .pictures: .picturesDirectory
        case .movies: .moviesDirectory
        case .music: .musicDirectory
        }
    }
}
