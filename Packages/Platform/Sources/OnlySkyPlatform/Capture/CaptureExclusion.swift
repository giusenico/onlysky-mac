import CoreGraphics
import Foundation

/// A running application as ScreenCaptureKit lists it.
struct ShareableApp: Equatable, Sendable {
    let bundleID: String
    let pid: pid_t
}

/// Which applications' windows are left out of screen captures (password managers,
/// Keychain Access, OnlySky itself).
///
/// Bundle IDs match case-insensitively. An excluded ID also covers helper processes whose bundle ID
/// extends it after a dot (`com.1password.1password` covers `com.1password.1password.helper`, not
/// `com.1password.1password2`). Apps without a bundle ID never match an entry.
enum CaptureExclusion {
    /// Lowercased and trimmed; empty entries dropped.
    static func normalize(_ bundleIDs: Set<String>) -> Set<String> {
        Set(bundleIDs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
    }

    /// `excluded` must already be normalized.
    static func isExcluded(bundleID: String, by excluded: Set<String>) -> Bool {
        let id = bundleID.lowercased()
        guard !id.isEmpty, !excluded.isEmpty else { return false }
        if excluded.contains(id) { return true }
        // Every dot-separated prefix of the ID: "a.b.c.helper" → "a.b.c", "a.b", "a".
        var prefix = Substring(id)
        while let dot = prefix.lastIndex(of: ".") {
            prefix = prefix[..<dot]
            if excluded.contains(String(prefix)) { return true }
        }
        return false
    }

    /// The pids whose windows must not be captured: apps matching `excluded` (normalized here), plus
    /// `ownPID` if given.
    static func excludedPIDs(_ apps: [ShareableApp], excluding excluded: Set<String>, ownPID: pid_t? = nil) -> Set<pid_t> {
        let normalized = normalize(excluded)
        var pids = Set(apps.filter { isExcluded(bundleID: $0.bundleID, by: normalized) }.map(\.pid))
        if let ownPID { pids.insert(ownPID) }
        return pids
    }
}

/// Keeps the capture filter for a short time: building it enumerates every window (tens of ms),
/// too slow for the settler's 80 ms polling. The filter is dropped when the excluded set or the main
/// display changes, on `invalidate()` (an application was launched), and after `lifetime`, so apps
/// started meanwhile are resolved again.
struct ExclusionFilterCache<Filter> {
    static var defaultLifetime: TimeInterval { 2 }

    let lifetime: TimeInterval
    /// Incremented by `invalidate()`; a resolution that started before it is not stored.
    private(set) var generation = 0
    private var entry: (filter: Filter, display: CGDirectDisplayID, exclusions: Set<String>, storedAt: TimeInterval)?

    init(lifetime: TimeInterval = ExclusionFilterCache.defaultLifetime) {
        self.lifetime = lifetime
    }

    func filter(display: CGDirectDisplayID, exclusions: Set<String>, now: TimeInterval) -> Filter? {
        guard let entry, entry.display == display, entry.exclusions == exclusions,
              now >= entry.storedAt, now - entry.storedAt < lifetime else { return nil }
        return entry.filter
    }

    mutating func store(_ filter: Filter, display: CGDirectDisplayID, exclusions: Set<String>, now: TimeInterval) {
        entry = (filter, display, exclusions, now)
    }

    /// Stores a filter built from an application list read at `resolvedAt` (a `generation` value);
    /// false, and nothing stored, if the cache was invalidated since.
    @discardableResult
    mutating func store(_ filter: Filter, display: CGDirectDisplayID, exclusions: Set<String>, now: TimeInterval, resolvedAt: Int) -> Bool {
        guard resolvedAt == generation else { return false }
        store(filter, display: display, exclusions: exclusions, now: now)
        return true
    }

    mutating func invalidate() {
        generation += 1
        entry = nil
    }
}
