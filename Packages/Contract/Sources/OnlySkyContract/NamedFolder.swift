// OnlySkyContract — a folder the owner names for a task in the background: one of the Mac's own six, or one inside it. Nothing else can be
// said with it: not the home folder, not the Library, not another disk.
import Foundation

public struct NamedFolder: Hashable, Sendable {
    public enum Place: String, CaseIterable, Sendable {
        case downloads, desktop, documents, pictures, movies, music

        /// As the Finder calls it.
        public var name: String {
            switch self {
            case .downloads: tr("Download", "Downloads")
            case .desktop: tr("Scrivania", "Desktop")
            case .documents: tr("Documenti", "Documents")
            case .pictures: tr("Immagini", "Pictures")
            case .movies: tr("Filmati", "Movies")
            case .music: tr("Musica", "Music")
            }
        }
    }

    public let place: Place
    /// The folders below the place, by their names on the disk; none for the place itself.
    public let path: [String]

    public init(_ place: Place, _ path: [String] = []) {
        self.place = place
        self.path = path
    }

    /// «Documenti/Vacanze».
    public var name: String { ([place.name] + path).joined(separator: "/") }

    /// This folder, or one inside it.
    public func holds(_ other: NamedFolder) -> Bool {
        place == other.place && other.path.starts(with: path)
    }
}
