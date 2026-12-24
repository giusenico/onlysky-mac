import AppKit
import os

/// What an installed app says it is for (`LSApplicationCategoryType` in its Info.plist).
public enum AppCategory {
    /// A chat or social app, by its own word: it covers those no list knows. Read from the disk once per app.
    @Sendable public static func isSocial(_ bundleID: String) -> Bool {
        guard !bundleID.isEmpty else { return false }
        if let known = known.withLock({ $0[bundleID] }) { return known }
        let info = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).flatMap { Bundle(url: $0)?.infoDictionary }
        let isSocial = isSocial(info)
        known.withLock { $0[bundleID] = isSocial }
        return isSocial
    }

    static func isSocial(_ info: [String: Any]?) -> Bool {
        info?["LSApplicationCategoryType"] as? String == "public.app-category.social-networking"
    }

    private static let known = OSAllocatedUnfairLock<[String: Bool]>(initialState: [:])
}
