import Foundation
import OnlySkyContract
import Synchronization

/// Why `VoiceprintStore` failed. Never says anything about the voice itself.
public enum VoiceprintStoreError: Error, Sendable, Equatable, LocalizedError {
    case cannotWrite
    case cannotDelete

    public var errorDescription: String? {
        switch self {
        case .cannotWrite: tr("non riesco a salvare la voce su questo Mac", "I can’t save the voice on this Mac")
        case .cannotDelete: tr("non riesco a cancellare la voce da questo Mac", "I can’t delete the voice from this Mac")
        }
    }
}

/// The learned voice in one file: readable by this user only (0600 from its first byte), replaced whole,
/// left out of backups. Nothing of it is ever logged.
///
/// `load()` answers `nil` ("no voice learned") for a file that is missing, damaged, from a future version, or
/// made for another model; it never deletes it.
public struct VoiceprintStore: Sendable {
    static let version = 1
    /// Prints of another model mean nothing to this one: change it with the model.
    static let model = "campplus-v2"
    /// Far more than a voice takes (about 1 KB).
    private static let largestFile = 64 * 1_024
    /// Saves and deletions one at a time, across every store in the process.
    private static let writing = Mutex(())

    private struct Header: Decodable {
        let version: Int
        let model: String
    }

    private struct Contents: Codable {
        let version: Int
        let model: String
        let voice: OwnerVoice
    }

    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// Where a save is written before it takes the file's place.
    var temporaryURL: URL { url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).tmp") }

    /// The learned voice, or `nil`. If others could read the file (a restored copy), closes it again.
    public func load() -> OwnerVoice? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        guard let size = attributes[.size] as? Int, size <= Self.largestFile, let data = try? Data(contentsOf: url),
            let header = try? JSONDecoder().decode(Header.self, from: data),
            header.version == Self.version, header.model == Self.model,
            let contents = try? JSONDecoder().decode(Contents.self, from: data)
        else {
            speechLog.error("The learned voice cannot be read (damaged, or another version); treated as not learned")
            return nil
        }
        if let permissions = attributes[.posixPermissions] as? Int, permissions & 0o077 != 0 { chmod(url.path, 0o600) }
        return contents.voice
    }

    /// Replaces the learned voice. If it fails, the one already learned stays. Makes the folder if missing.
    public func save(_ voice: OwnerVoice) throws {
        try Self.writing.withLock { _ in
            do {
                let data = try JSONEncoder().encode(Contents(version: Self.version, model: Self.model, voice: voice))
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700])
                try write(data)
            } catch {
                let reason = errno  // before the clean-up changes it
                unlink(temporaryURL.path)
                speechLog.error("The learned voice could not be saved (errno \(reason, privacy: .public))")
                throw VoiceprintStoreError.cannotWrite
            }
        }
    }

    /// Forgets the voice: removes the file, and what an interrupted save may have left. Fine if there is none.
    public func delete() throws {
        try Self.writing.withLock { _ in
            for path in [temporaryURL.path, url.path] where unlink(path) != 0 && errno != ENOENT {
                speechLog.error("The learned voice could not be deleted (errno \(errno, privacy: .public))")
                throw VoiceprintStoreError.cannotDelete
            }
        }
    }

    /// Writes a new file nobody else can ever read, then puts it in place in one step.
    private func write(_ data: Data) throws {
        var temporary = temporaryURL
        unlink(temporary.path)
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw VoiceprintStoreError.cannotWrite }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try file.write(contentsOf: data)
        try file.synchronize()
        try file.close()
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? temporary.setResourceValues(values)
        guard rename(temporary.path, url.path) == 0 else { throw VoiceprintStoreError.cannotWrite }
    }
}
