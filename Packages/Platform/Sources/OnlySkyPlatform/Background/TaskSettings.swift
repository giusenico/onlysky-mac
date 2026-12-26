// The settings of a task that leaves something alone name it, and `ps` shows the arguments of every program to every account on the Mac. So they go in a
// file that only the owner can read, there as long as the child is. `--settings` takes its path ("Path to a settings JSON file or an inline JSON string",
// https://code.claude.com/docs/en/cli-reference, December 2026) with the same precedence, and `~/…` and `./…` mean there what they mean inline: only a rule
// that begins with one `/` starts from the file's own folder (.../permissions), and `ReaderReach` has none.
//
// What Claude Code does with a file that is not there is written nowhere: so it is read back before the child starts, and stays until the child has ended.
import Darwin
import Foundation

struct TaskSettings {
    let file: URL

    /// Throws when it cannot be kept to the owner alone, or is not there as it should be: then nothing may start.
    init(_ text: String, in folder: URL) throws {
        let ownerOnly: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: ownerOnly)
        try FileManager.default.setAttributes(ownerOnly, ofItemAtPath: folder.path)
        // The process it is of: `sweep` leaves alone that of an OnlySky still running.
        file = folder.appendingPathComponent("\(getpid())-\(UUID().uuidString).json")
        let descriptor = open(file.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: Data(text.utf8))
            try handle.close()
            guard try Data(contentsOf: file) == Data(text.utf8) else { throw POSIXError(.EIO) }
        } catch {
            remove()
            throw error
        }
    }

    func remove() { unlink(file.path) }

    /// Those of an OnlySky that ended before it could remove them.
    static func sweep(_ folder: URL) {
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            if let process = pid_t(file.lastPathComponent.prefix { $0 != "-" }), process > 0, kill(process, 0) == 0 || errno != ESRCH { continue }
            unlink(file.path)
        }
    }
}
