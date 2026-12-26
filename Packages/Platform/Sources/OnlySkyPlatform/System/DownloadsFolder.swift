import Foundation
import os

/// The names of what is in the Downloads folder, for who waits for one to be finished. No file is opened, and macOS asks the owner for the folder
/// only when it is told to (`ask`): without the permission there is no answer.
public enum DownloadsFolder {
    /// Nil when macOS has not let OnlySky into the folder.
    public static func names() -> [String]? {
        folder.flatMap { names(in: $0, isAllowed: { hasOpened.withLock { $0 } || isAllowed(preflight: systemPreflight) }) }
    }

    /// Nobody has asked the owner yet: `ask` would.
    public static var isUndecided: Bool { !hasOpened.withLock { $0 } && isUndecided(preflight: systemPreflight) }

    /// Looks into the folder, which makes macOS ask the owner if it never has. Returns once they have answered, however long that takes.
    public static func ask() async {
        guard let folder else { return }
        // A thread of its own: it stands still under the system's panel.
        await withCheckedContinuation { continuation in
            Thread.detachNewThread {
                if (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) != nil { hasOpened.withLock { $0 = true } }
                continuation.resume()
            }
        }
    }

    private static let hasOpened = OSAllocatedUnfairLock(initialState: false)
    private static var folder: URL? { FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first }

    static func names(in folder: URL, isAllowed: () -> Bool) -> [String]? {
        guard isAllowed() else { return nil }
        return try? FileManager.default.contentsOfDirectory(atPath: folder.path)
    }

    /// Reading the folder is what makes the system ask, so the permission is looked up first: the folder's own, or the one for the whole
    /// disk. The call is not in the public headers: if a future system has not got it, the answer is no.
    static func isAllowed(preflight: ((String) -> Int)?) -> Bool {
        guard let preflight else { return false }
        return [ownService, "kTCCServiceSystemPolicyAllFiles"].contains { preflight($0) == granted }
    }

    static func isUndecided(preflight: ((String) -> Int)?) -> Bool {
        guard let preflight, !isAllowed(preflight: preflight) else { return false }
        return preflight(ownService) == unknown
    }

    private static let ownService = "kTCCServiceSystemPolicyDownloadsFolder"
    private static let (granted, unknown) = (0, 2)
    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int

    static let systemPreflight: (@Sendable (String) -> Int)? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/TCC.framework/TCC", RTLD_LAZY), let symbol = dlsym(library, "TCCAccessPreflight") else { return nil }
        let preflight = unsafeBitCast(symbol, to: Preflight.self)
        return { preflight($0 as CFString, nil) }
    }()
}
