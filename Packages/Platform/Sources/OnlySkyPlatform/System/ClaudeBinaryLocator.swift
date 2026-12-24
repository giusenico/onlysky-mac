import Foundation

/// Finds the user's `claude` executable. An app launched from Finder does not inherit the shell PATH,
/// so well-known install locations are checked after the PATH entries.
///
/// Only absolute PATH entries are searched (a "." or empty entry would run `./claude` from the
/// current directory). A candidate is used only if, symlinks resolved, it is a regular file this
/// process may execute, not writable by group or others, and neither its directory nor the directory
/// holding the candidate (where a symlink could be swapped) is world-writable. The URL returned is
/// the resolved file that was checked.
public enum ClaudeBinaryLocator {
    public static func locate() -> URL? {
        locate(
            path: ProcessInfo.processInfo.environment["PATH"],
            home: FileManager.default.homeDirectoryForCurrentUser.path,
            trustedExecutable: trustedExecutable(atPath:)
        )
    }

    /// Well-known install locations, relative to the home directory when they start with "~/".
    static let wellKnownLocations = [
        "~/.local/bin/claude",
        "/opt/homebrew/bin/claude",
        "/usr/local/bin/claude",
        "~/.claude/local/claude",
    ]

    /// `trustedExecutable`: the resolved path of a candidate that may be run, nil to skip it.
    static func locate(path: String?, home: String, trustedExecutable: (String) -> String?) -> URL? {
        let fromPath = (path ?? "")
            .split(separator: ":")
            .map(String.init)
            .filter { $0.hasPrefix("/") }
            .map { ($0 as NSString).appendingPathComponent("claude") }
        let wellKnown = wellKnownLocations.map { location in
            location.hasPrefix("~/") ? (home as NSString).appendingPathComponent(String(location.dropFirst(2))) : location
        }
        for candidate in fromPath + wellKnown where candidate.hasPrefix("/") {
            if let trusted = trustedExecutable(candidate) { return URL(fileURLWithPath: trusted) }
        }
        return nil
    }

    /// The candidate's real path if it may be run (see the type's documentation); nil otherwise.
    /// Reads file metadata only: nothing is executed.
    static func trustedExecutable(atPath candidate: String) -> String? {
        guard candidate.hasPrefix("/"), let resolved = realPath(candidate) else { return nil }
        var file = stat()
        guard stat(resolved, &file) == 0,
              file.st_mode & S_IFMT == S_IFREG,
              file.st_mode & (S_IWGRP | S_IWOTH) == 0,
              access(resolved, X_OK) == 0 else { return nil }
        let directories = [(candidate as NSString).deletingLastPathComponent, (resolved as NSString).deletingLastPathComponent]
        for directory in directories {
            var info = stat()
            guard stat(directory, &info) == 0, info.st_mode & S_IWOTH == 0 else { return nil }
        }
        return resolved
    }

    private static func realPath(_ path: String) -> String? {
        guard let pointer = realpath(path, nil) else { return nil }
        defer { free(pointer) }
        return String(cString: pointer)
    }
}
