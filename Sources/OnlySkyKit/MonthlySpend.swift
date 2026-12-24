// OnlySkyKit — the monthly API spend cap («Tetto mensile di spesa con avviso all'80%»).
//
// One small JSON file per calendar month in `~/Library/Application Support/OnlySky/usage/` (directory
// 0700, files 0600), written atomically (a private temporary file renamed over the month's file) under an
// exclusive lock, so sessions in one process and in several processes add up without losing spend. The
// figures come from the session's cost meter, the same one that prices every response of the executor,
// the risk scorer and the planner (one source, no double count). Background tasks run on the user's own
// Claude Code login (subscription plan), not on API credit: they never touch the meter and are not counted.
//
// A month's file that cannot be read (bad JSON, another month's data, a negative or non-finite figure) is
// never reset nor overwritten: it is reported, and model routes are refused until the user fixes or
// removes it. Instant commands and label matches need no model and keep working.
import Darwin
import Foundation

/// One calendar month of API spend, as `Session.monthlySpend` shows it.
public struct MonthlySpend: Equatable, Sendable {
    /// The default monthly cap ($100).
    public static let defaultCapUSD: Double = 100
    /// The share of the cap at which the one-time monthly warning is given.
    public static let warningFraction: Double = 0.8

    /// The calendar month, `YYYY-MM`.
    public let month: String
    /// Spent this month, the current turn's not yet recorded spend included.
    public let spentUSD: Double
    public let capUSD: Double
    /// Why the month's figures cannot be read (a readable Italian message); model routes are refused while
    /// it is set. nil when they can.
    public let unreadable: String?

    public init(month: String, spentUSD: Double, capUSD: Double, unreadable: String? = nil) {
        self.month = month
        self.spentUSD = spentUSD
        self.capUSD = capUSD
        self.unreadable = unreadable
    }

    /// The cap is reached: model-backed routes are refused.
    public var capReached: Bool { spentUSD >= capUSD }

    /// Why a model request may not go out this month (the ledger is unreadable or unwritable, or the cap
    /// is reached), as a readable message; nil when it may.
    public var refusal: String? {
        if let unreadable { return unreadable }
        return capReached ? Messages.monthlyCapReached(spentUSD: spentUSD, capUSD: capUSD) : nil
    }
}

/// The persisted monthly totals. Thread-safe; every instance on the same folder sees the same figures.
final class MonthlyLedger: Sendable {
    /// `~/Library/Application Support/OnlySky/usage`.
    static var defaultDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return support.appendingPathComponent("OnlySky", isDirectory: true).appendingPathComponent("usage", isDirectory: true)
    }

    /// Gregorian months in the user's time zone.
    /// The ledger in Application Support, on the wall clock and the user's calendar.
    static var live: MonthlyLedger {
        MonthlyLedger(directory: defaultDirectory, now: { Date() }, calendar: localCalendar)
    }

    static var localCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    /// What `add` did.
    struct Update: Sendable {
        let spend: MonthlySpend
        /// This addition crossed the warning threshold, and the month had not been warned yet.
        let warn: Bool
    }

    let directory: URL
    private let now: @Sendable () -> Date
    private let calendar: Calendar
    /// A failure to write the month's file: until a write succeeds, the figures are not trustworthy.
    private let writeFailure = LockedState<String?>(nil)

    /// Serializes this process's writers (`flock` then serializes processes).
    private static let processLock = NSLock()

    init(directory: URL, now: @escaping @Sendable () -> Date, calendar: Calendar) {
        self.directory = directory
        self.now = now
        self.calendar = calendar
    }

    /// The current month's figures as stored.
    func spend(capUSD: Double) -> MonthlySpend {
        let month = currentMonth()
        if let failure = writeFailure.withLock({ $0 }) {
            return MonthlySpend(month: month, spentUSD: 0, capUSD: capUSD, unreadable: failure)
        }
        switch read(month) {
        case .missing:
            return MonthlySpend(month: month, spentUSD: 0, capUSD: capUSD)
        case .stored(let file):
            return MonthlySpend(month: month, spentUSD: file.spentUSD, capUSD: capUSD)
        case .unreadable(let message):
            return MonthlySpend(month: month, spentUSD: 0, capUSD: capUSD, unreadable: message)
        }
    }

    /// Adds `usd` to the current month; nil when nothing could be recorded (an unreadable file, which is
    /// left as it is, or a failed write). Crossing `warningFraction` of `capUSD` the first time in a month
    /// sets `warn` (once per month, across sessions and processes).
    /// Spend made outside a session (`onlysky bench`): added as is. The 80% warning when this crossed
    /// it, the failure when it could not be written, else nil.
    func recordOutsideSession(_ usd: Double, capUSD: Double) -> String? {
        guard usd.isFinite, usd > 0 else { return nil }
        guard let update = add(usd, capUSD: capUSD) else { return spend(capUSD: capUSD).unreadable }
        return update.warn ? Messages.monthlyWarning(spentUSD: update.spend.spentUSD, capUSD: update.spend.capUSD) : nil
    }

    func add(_ usd: Double, capUSD: Double) -> Update? {
        guard usd.isFinite, usd > 0 else { return nil }
        let month = currentMonth()
        Self.processLock.lock()
        defer { Self.processLock.unlock() }
        do {
            try prepareDirectory()
            let lock = try FileLock(directory.appendingPathComponent(".lock"))
            defer { lock.release() }
            var file: LedgerFile
            switch read(month) {
            case .missing: file = LedgerFile(month: month)
            case .stored(let stored): file = stored
            case .unreadable: return nil
            }
            file.spentUSD += usd
            var warn = false
            if file.spentUSD >= capUSD * MonthlySpend.warningFraction, !file.warned(for: capUSD) {
                file.warned = true
                file.warnedCapUSD = capUSD
                warn = true
            }
            try write(file)
            writeFailure.withLock { $0 = nil }
            return Update(spend: MonthlySpend(month: month, spentUSD: file.spentUSD, capUSD: capUSD), warn: warn)
        } catch {
            writeFailure.withLock { $0 = Messages.monthlyLedgerUnwritable(directory.path, error) }
            return nil
        }
    }

    // MARK: - Files

    func fileURL(_ month: String) -> URL {
        directory.appendingPathComponent("\(month).json")
    }

    private func currentMonth() -> String {
        let parts = calendar.dateComponents([.year, .month], from: now())
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }

    private enum Reading {
        case missing
        case stored(LedgerFile)
        case unreadable(String)
    }

    private func read(_ month: String) -> Reading {
        let url = fileURL(month)
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return .missing
        } catch {
            return .unreadable(Messages.monthlyLedgerUnreadable(url.path))
        }
        guard let file = try? JSONDecoder().decode(LedgerFile.self, from: data), file.isValid(for: month) else {
            return .unreadable(Messages.monthlyLedgerUnreadable(url.path))
        }
        return .stored(file)
    }

    private func prepareDirectory() throws {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    }

    /// A private temporary file in the same folder, then `rename` over the month's file: readers see the
    /// old figures or the new ones, never half a file.
    private func write(_ file: LedgerFile) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(file)
        let target = fileURL(file.month)
        let temporary = directory.appendingPathComponent(".\(file.month).json.\(UUID().uuidString).tmp")
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        var written = 0
        let ok = data.withUnsafeBytes { buffer -> Bool in
            while written < buffer.count {
                let result = Darwin.write(descriptor, buffer.baseAddress! + written, buffer.count - written)
                if result < 0 {
                    if errno == EINTR { continue }
                    return false
                }
                written += result
            }
            return fsync(descriptor) == 0
        }
        let failure = errno
        close(descriptor)
        guard ok, rename(temporary.path, target.path) == 0 else {
            let code = ok ? errno : failure
            unlink(temporary.path)
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
    }
}

/// The month's file.
private struct LedgerFile: Codable {
    var version = 1
    var month: String
    var spentUSD = 0.0
    /// The 80% warning was given this month.
    var warned = false
    /// The cap the warning was given for: raising the cap above it re-arms the warning. Absent in a file
    /// written before it existed (then the warning counts as given for any cap).
    var warnedCapUSD: Double?

    init(month: String) {
        self.month = month
    }

    /// The month's warning was already given for this cap (or a higher one).
    func warned(for capUSD: Double) -> Bool {
        guard warned else { return false }
        guard let warnedCapUSD else { return true }
        return capUSD <= warnedCapUSD + 1e-9
    }

    func isValid(for month: String) -> Bool {
        version == 1 && self.month == month && spentUSD.isFinite && spentUSD >= 0
    }
}

/// An exclusive `flock` on a lock file (0600), held until `release`. Blocks while another writer holds it.
private struct FileLock {
    private let descriptor: Int32

    init(_ url: URL) throws {
        let descriptor = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        while flock(descriptor, LOCK_EX) != 0 {
            guard errno == EINTR else {
                let code = errno
                close(descriptor)
                throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
            }
        }
        self.descriptor = descriptor
    }

    func release() {
        flock(descriptor, LOCK_UN)
        close(descriptor)
    }
}
