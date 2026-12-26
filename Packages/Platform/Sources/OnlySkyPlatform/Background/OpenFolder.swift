// A folder held open, for `FolderWork`: everything is done by name inside it, never by a path that a link could turn elsewhere.
import Darwin
import Foundation

/// The same file, whatever its name.
struct FileIdentity: Equatable, Sendable {
    let device: dev_t
    let number: ino_t
}

/// A file as it was left: written in since, however little and in place, it is no longer this one.
struct WrittenFile: Equatable, Sendable {
    let identity: FileIdentity
    let size: off_t
    let seconds: time_t
    let nanoseconds: Int
}

final class OpenFolder {
    private let descriptor: Int32
    /// Names tried when one is taken: «a 2», «a 3»…
    private static let maxCopies = 1000

    private init(descriptor: Int32) { self.descriptor = descriptor }

    /// `path` without links anywhere in it.
    convenience init?(path: String) {
        guard let real = realpath((path as NSString).deletingLastPathComponent, nil) else { return nil }
        defer { free(real) }
        let descriptor = Darwin.open(String(cString: real) + "/" + (path as NSString).lastPathComponent, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard descriptor >= 0 else { return nil }
        self.init(descriptor: descriptor)
    }

    deinit { close(descriptor) }

    /// The folder at `names` inside this one. With `making`, those missing are made, each told as it is.
    func open(_ names: ArraySlice<String>, making: (([String]) -> Void)? = nil) -> OpenFolder? {
        var folder = self
        for (index, name) in names.enumerated() {
            if let making, mkdirat(folder.descriptor, name, 0o755) == 0 { making(Array(names.prefix(index + 1))) }
            let next = openat(folder.descriptor, name, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
            guard next >= 0 else { return nil }
            folder = OpenFolder(descriptor: next)
        }
        return folder
    }

    func open(_ names: [String], making: (([String]) -> Void)? = nil) -> OpenFolder? { open(names[...], making: making) }

    func identity(of name: String) -> FileIdentity? {
        status(of: name).map { FileIdentity(device: $0.st_dev, number: $0.st_ino) }
    }

    func written(_ name: String) -> WrittenFile? {
        status(of: name).map {
            WrittenFile(identity: FileIdentity(device: $0.st_dev, number: $0.st_ino), size: $0.st_size, seconds: $0.st_mtimespec.tv_sec, nanoseconds: $0.st_mtimespec.tv_nsec)
        }
    }

    /// Moves `name` into `folder`, as `newName` or, when that is taken, with a number after it: the name it got.
    func rename(_ name: String, to newName: String, in folder: OpenFolder) -> String? {
        let isFolder = status(of: name).map { $0.st_mode & S_IFMT == S_IFDIR } ?? false
        return Self.firstFree(newName, isFolder: isFolder) { candidate in
            renameatx_np(descriptor, name, folder.descriptor, candidate, UInt32(RENAME_EXCL)) == 0
        }
    }

    /// A new file, readable by all as the Finder makes them; never one that is there.
    func write(_ data: Data, as newName: String) -> (String, WrittenFile)? {
        var file: Int32 = -1
        let name = Self.firstFree(newName, isFolder: false) { candidate in
            file = openat(descriptor, candidate, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o644)
            return file >= 0
        }
        guard let name else { return nil }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        guard (try? handle.write(contentsOf: data)) != nil, (try? handle.close()) != nil, let written = written(name) else {
            // The disk is full: half a file is of no use, and it is this one's own.
            unlinkat(descriptor, name, 0)
            return nil
        }
        return (name, written)
    }

    /// What the Finder leaves in a folder it has shown does not count.
    func removeIfEmpty(_ name: String) {
        guard unlinkat(descriptor, name, AT_REMOVEDIR) != 0, let folder = open([name]) else { return }
        let inside = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        guard inside == [".DS_Store"] else { return }
        unlinkat(folder.descriptor, ".DS_Store", 0)
        unlinkat(descriptor, name, AT_REMOVEDIR)
    }

    private var path: String {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(descriptor, F_GETPATH, &buffer) == 0 else { return "" }
        return String(cString: buffer)
    }

    private func status(of name: String) -> stat? {
        var status = stat()
        return fstatat(descriptor, name, &status, AT_SYMLINK_NOFOLLOW) == 0 ? status : nil
    }

    /// «a.txt», then «a 2.txt», «a 3.txt»…: the first that `attempt` takes. Any other failure ends it.
    private static func firstFree(_ name: String, isFolder: Bool, _ attempt: (String) -> Bool) -> String? {
        let ending = isFolder && !FolderPath.isPackage(name) ? "" : (name as NSString).pathExtension
        let base = ending.isEmpty ? name : (name as NSString).deletingPathExtension
        for copy in 1...maxCopies {
            let candidate = copy == 1 ? name : "\(base) \(copy)" + (ending.isEmpty ? "" : "." + ending)
            if attempt(candidate) { return candidate }
            guard errno == EEXIST else { return nil }
        }
        return nil
    }
}
