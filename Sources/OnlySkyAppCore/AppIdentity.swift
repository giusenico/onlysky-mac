// OnlySkyAppCore — the settings' app lists show each app by name and icon. The model keeps storing bundle
// IDs; this only resolves them for display, through Launch Services' database and the file system
// (`NSWorkspace.urlForApplication`, `FileManager.displayName`, `NSWorkspace.icon(forFile:)`): none of these
// launches the app. An app that is not installed is shown by its bundle ID.
import AppKit

/// An installed app: the name Finder shows (without «.app») and where it is.
public struct ResolvedApp: Equatable, Sendable {
    public let name: String
    public let url: URL

    public init(name: String, url: URL) {
        self.name = name
        self.url = url
    }
}

@MainActor
public protocol AppResolving: AnyObject {
    /// The installed app with this bundle ID, if any.
    func resolve(_ bundleID: String) -> ResolvedApp?
    func icon(for app: ResolvedApp) -> NSImage
}

/// The real lookup, cached for the process (the lists are short and asked for on every redraw).
@MainActor
public final class LiveAppResolver: AppResolving {
    public static let shared = LiveAppResolver()
    private var cache: [String: ResolvedApp?] = [:]
    private var icons: [URL: NSImage] = [:]

    public init() {}

    public func resolve(_ bundleID: String) -> ResolvedApp? {
        if let cached = cache[bundleID] { return cached }
        let resolved = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .map { ResolvedApp(name: AppBundle.displayName(at: $0), url: $0) }
        cache[bundleID] = resolved
        return resolved
    }

    public func icon(for app: ResolvedApp) -> NSImage {
        if let icon = icons[app.url] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: app.url.path)
        icons[app.url] = icon
        return icon
    }
}

/// Reading an `.app` on disk (never launching it).
public enum AppBundle {
    /// The name Finder shows, without «.app».
    public static func displayName(at url: URL) -> String {
        var name = FileManager.default.displayName(atPath: url.path)
        if name.lowercased().hasSuffix(".app") { name = String(name.dropLast(4)) }
        return name.isEmpty ? url.deletingPathExtension().lastPathComponent : name
    }

    /// The bundle ID of a chosen `.app`, from its Info.plist; nil for anything else.
    public static func bundleID(at url: URL) -> String? {
        guard url.pathExtension.lowercased() == "app" else { return nil }
        return Bundle(url: url)?.bundleIdentifier
    }
}

/// An app list as shown: the owner's additions on top, then the installed defaults; the locked defaults that
/// are not installed folded into one disclosure row (still in the model, still enforced).
public struct AppListGroups: Equatable, Sendable {
    public let shown: [AppListEntry]
    public let folded: [AppListEntry]
}

/// One row of an app list.
public struct AppListEntry: Equatable, Identifiable, Sendable {
    /// The bundle ID (what the model stores).
    public let id: String
    /// The app's name, or the bundle ID when it is not installed.
    public let name: String
    public let app: ResolvedApp?
    public let isLocked: Bool

    public var isInstalled: Bool { app != nil }

    /// The rows, by name (then bundle ID, so equal names never swap places).
    @MainActor
    public static func entries(_ ids: Set<String>, resolver: AppResolving, isLocked: (String) -> Bool) -> [AppListEntry] {
        ids.map { id in
            let app = resolver.resolve(id)
            return AppListEntry(id: id, name: app?.name ?? id, app: app, isLocked: isLocked(id))
        }
        .sorted { lhs, rhs in
            switch lhs.name.localizedStandardCompare(rhs.name) {
            case .orderedAscending: return true
            case .orderedDescending: return false
            case .orderedSame: return lhs.id < rhs.id
            }
        }
    }

    /// `entries` (already in order) grouped for display; each group keeps that order.
    public static func grouped(_ entries: [AppListEntry]) -> AppListGroups {
        AppListGroups(
            shown: entries.filter { !$0.isLocked } + entries.filter { $0.isLocked && $0.isInstalled },
            folded: entries.filter { $0.isLocked && !$0.isInstalled }
        )
    }
}
