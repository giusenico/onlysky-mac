// A path written by the model, relative to the folder it worked in: read into names, or refused. What the names lead to on the disk is checked by
// `FolderWork`, which opens them one at a time and follows no link.
import Foundation
import UniformTypeIdentifiers

struct FolderPath: Equatable {
    let names: [String]

    var name: String { names[names.count - 1] }
    var parents: ArraySlice<String> { names.dropLast() }

    private static let maxDepth = 16

    /// Whether a name has an invisible mark, as WhatsApp's pictures do.
    var isMarked: Bool { names.contains(where: Self.hasMark) }

    /// - Parameter isKnown: whether a name with an invisible mark may stay: only one that is on the disk so.
    init?(_ text: String, isKnown: (String) -> Bool = { _ in false }) {
        let text = text.hasPrefix("./") ? String(text.dropFirst(2)) : text
        guard text.utf8.count <= 1024, !text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else { return nil }
        // By scalars, as the disk reads it: a slash with an accent on it is still a slash.
        let names = text.unicodeScalars.split(separator: "/", omittingEmptySubsequences: false).map { String($0) }
        guard names.count <= Self.maxDepth, names.allSatisfy({ Self.isPlain($0) && (!Self.hasMark($0) || isKnown($0)) }) else { return nil }
        self.names = names
    }

    /// No «..» nor hidden name («.git»), no home folder («~»), nothing empty (a path from the disk begins with an empty name).
    private static func isPlain(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, name.utf8.count <= 255 else { return false }
        return first != "." && first != "~"
    }

    /// The marks that turn text around, and the like: with one, a name does not read as it is.
    private static func hasMark(_ name: String) -> Bool {
        name.unicodeScalars.contains { $0.properties.generalCategory == .format && $0 != "\u{200C}" && $0 != "\u{200D}" }
    }

    // MARK: - Kinds of file

    /// Plain text, for what the task writes: nothing that does something when opened.
    static let newFileKinds: Set<String> = ["txt", "md", "csv"]

    /// A rename must not turn a file into another kind: a text that a double click runs, a folder that becomes an app.
    static func keepsKind(from: String, to: String) -> Bool {
        let (old, new) = (kind(of: from), kind(of: to))
        guard old != new else { return true }
        let (oldType, newType) = (declared(old), declared(new))
        if let oldType { return oldType == newType }
        return !runs(new, newType)
    }

    /// Folders that the Finder shows as one file.
    static func isPackage(_ name: String) -> Bool {
        let type = declared(kind(of: name))
        return type?.conforms(to: .package) == true || type?.conforms(to: .bundle) == true || kind(of: name) == "app"
    }

    static func kind(of name: String) -> String { (name as NSString).pathExtension.lowercased() }

    private static func declared(_ kind: String) -> UTType? {
        guard !kind.isEmpty, let type = UTType(filenameExtension: kind) ?? UTType(filenameExtension: kind, conformingTo: .package), type.isDeclared else { return nil }
        return type
    }

    private static func runs(_ kind: String, _ type: UTType?) -> Bool {
        let types: [UTType] = [.executable, .script, .package, .bundle, .diskImage, .html, .internetLocation, .aliasFile]
        return acting.contains(kind) || types.contains { type?.conforms(to: $0) == true }
    }

    private static let acting: Set<String> = [
        "app", "command", "tool", "terminal", "sh", "zsh", "bash", "csh", "py", "rb", "pl", "js", "jar", "scpt", "applescript", "workflow", "action", "shortcut", "pkg", "mpkg", "dmg", "iso", "webloc", "inetloc", "fileloc",
        "html", "htm", "svg", "mobileconfig", "prefpane", "plist",
    ]
}
