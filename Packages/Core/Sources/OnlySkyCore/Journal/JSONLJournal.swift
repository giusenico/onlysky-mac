// OnlySkyCore — the local journal: one JSON line per turn, one file per day.
import Foundation

public protocol JournalWriting: Sendable {
    func append(_ record: TurnRecord)
}

/// Writes `yyyy-MM-dd.jsonl` files (day of `TurnRecord.startedAt`, local time) in `directory`, creating it
/// if missing (mode 0700; files 0600). Append-only; writes are serialised by a lock and use `O_APPEND`, so
/// lines never interleave, even with another process writing the same file. Dates are ISO-8601.
/// `append` never throws: a journal failure must not break a turn.
public final class JSONLJournal: JournalWriting, @unchecked Sendable {
    public let directory: URL
    private let timeZone: TimeZone
    private let lock = NSLock()
    private var failures = 0

    public convenience init(directory: URL) {
        self.init(directory: directory, timeZone: .current)
    }

    init(directory: URL, timeZone: TimeZone) {
        self.directory = directory
        self.timeZone = timeZone
    }

    /// Appends failed since creation (encoding or I/O). For diagnostics only.
    var writeFailures: Int {
        lock.lock()
        defer { lock.unlock() }
        return failures
    }

    public func append(_ record: TurnRecord) {
        var record = record
        // JSON has no NaN or infinity: keep the line rather than lose it.
        if !record.costUSD.isFinite { record.costUSD = 0 }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard var line = try? encoder.encode(record) else {
            countFailure()
            return
        }
        line.append(0x0A)

        lock.lock()
        defer { lock.unlock() }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            try Self.appendBytes(line, to: fileURL(for: record.startedAt))
        } catch {
            failures += 1
        }
    }

    func fileURL(for date: Date) -> URL {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        let name = String(format: "%04d-%02d-%02d.jsonl", day.year ?? 0, day.month ?? 0, day.day ?? 0)
        return directory.appendingPathComponent(name, isDirectory: false)
    }

    private func countFailure() {
        lock.lock()
        failures += 1
        lock.unlock()
    }

    private struct WriteError: Error {
        let code: Int32
    }

    private static func appendBytes(_ data: Data, to url: URL) throws {
        let descriptor = open(url.path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw WriteError(code: errno) }
        defer { close(descriptor) }
        try data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            guard let base = buffer.baseAddress else { return }
            var offset = 0
            while offset < buffer.count {
                let written = write(descriptor, base + offset, buffer.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    throw WriteError(code: errno)
                }
                offset += written
            }
        }
    }
}
