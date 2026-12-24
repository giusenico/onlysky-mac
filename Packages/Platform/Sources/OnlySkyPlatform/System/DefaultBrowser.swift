import AppKit
import Foundation

/// The app that opens web addresses.
public enum DefaultBrowser {
    /// The name with which `open "…"` finds the app that NSWorkspace would open an https address with. Nil when
    /// there is none, or `open` would not find it (not in the Applications folders and not running). Opens
    /// nothing, needs no permission and no network. The app list is the actor's, read from disk at most every 60 s.
    public static func appName() -> String? {
        appName(handler: systemHandler, candidates: ApplicationCatalog.shared.candidates)
    }

    /// An app as NSWorkspace names it: where it is, and its bundle ID.
    struct Handler: Equatable {
        let url: URL
        let bundleID: String?
    }

    static func appName(handler: () -> Handler?, candidates: () -> [AppCandidate]) -> String? {
        guard let browser = handler() else { return nil }
        let place = browser.url.resolvingSymlinksInPath().path
        func isBrowser(_ app: AppCandidate) -> Bool {
            if let id = app.bundleID, let other = browser.bundleID { return id.lowercased() == other.lowercased() }
            return app.url?.resolvingSymlinksInPath().path == place
        }
        let apps = candidates()
        return apps.first(where: isBrowser)?.names.first { name in
            AppResolver.resolve(name, among: apps).map(isBrowser) ?? false
        }
    }

    private static func systemHandler() -> Handler? {
        guard let address = URL(string: "https://example.com"),
              let url = NSWorkspace.shared.urlForApplication(toOpen: address) else { return nil }
        return Handler(url: url, bundleID: Bundle(url: url)?.bundleIdentifier)
    }
}
