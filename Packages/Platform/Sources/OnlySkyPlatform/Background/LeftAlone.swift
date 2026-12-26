// What a plan leaves where it is, whatever Claude Code proposed: downloads still under way, which would break, and what an app looks for in one place
// (the libraries of Photos and Music, a project of Logic, any package). A step about one is passed over and told; the rest is done.
// What the owner wants left alone (`FolderExceptions`) is another matter: a plan that touches that is refused whole, by `FolderWork`.
import Foundation

final class LeftAlone {
    private static let underWay: Set<String> = ["crdownload", "part", "partial", "download", "opdownload"]
    private static let libraries: Set<String> = [
        "photoslibrary", "photolibrary", "migratedphotolibrary", "aplibrary", "musiclibrary", "tvlibrary", "imovielibrary", "theater", "fcpbundle", "logicx", "band",
    ]
    /// A folder that holds one of these is the app's, with all that is in it.
    private static let media: Set<String> = ["musiclibrary", "tvlibrary"]
    private static let appFolders: Set<String> = ["photo booth library", "audio music apps", "itunes", "garageband"]
    /// How much is looked at inside the folders of one plan, to know whether they hold any of this.
    private var toLookAt = 20_000

    private let folder: URL
    private var ofAnApp: [[String]: Bool] = [:]
    /// Where what was passed over would have gone: a later step from there finds nothing.
    private var missing: [[String]] = []

    init(in folder: URL) { self.folder = folder }

    /// True: `from` stays where it is.
    func holds(_ from: FolderPath, to: FolderPath) -> Bool {
        let stays = missing.contains { from.names.starts(with: $0) } || Self.isNamedSo(from.name) || isOfAnApp(from.parents) || isOfAnApp(to.parents) || isOnDisk(from)
        if stays { missing.append(to.names) }
        return stays
    }

    func holds(newFile path: FolderPath) -> Bool { isOfAnApp(path.parents) }

    private static func isNamedSo(_ name: String) -> Bool {
        let kind = FolderPath.kind(of: name)
        return underWay.contains(kind) || libraries.contains(kind)
    }

    /// A package, a folder of an app's or one with any of this inside.
    private func isOnDisk(_ path: FolderPath) -> Bool {
        let url = url(of: path.names)
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]), values.isDirectory == true else { return false }
        if values.isPackage == true || FolderPath.isPackage(path.name) || isOfAnApp(path.names[...]) { return true }
        let inside = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants])
        while toLookAt > 0, let next = inside?.nextObject() as? URL {
            toLookAt -= 1
            if Self.isNamedSo(next.lastPathComponent) || Self.appFolders.contains(next.lastPathComponent.lowercased()) { return true }
        }
        return false
    }

    /// The folder at `names`, or one it is in.
    private func isOfAnApp(_ names: ArraySlice<String>) -> Bool {
        let names = Array(names)
        if let known = ofAnApp[names] { return known }
        let url = url(of: names)
        let inside = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        // In the folder of the task itself, a library may be an old copy that lies among the rest.
        let holdsLibrary = inside.contains { Self.media.contains(FolderPath.kind(of: $0)) } && (!names.isEmpty || inside.contains("Media.localized"))
        let isIt = Self.appFolders.contains(url.lastPathComponent.lowercased()) || holdsLibrary || !names.isEmpty && isOfAnApp(names.dropLast())
        ofAnApp[names] = isIt
        return isIt
    }

    private func url(of names: [String]) -> URL { names.reduce(folder) { $0.appendingPathComponent($1) } }
}
