// OnlySkyPlatform — the names an app goes by. A Mac in English shows «Chess» to an owner who says «scacchi»: an app's bundle has its
// name in every language it speaks.
import Foundation

public enum AppNames {
    /// The languages OnlySky understands, whatever the Mac's own is.
    static let languages = ["it", "en"]

    /// Every name of the app with this bundle ID, installed or running; none if it is neither. The list is the actor's, read from disk at
    /// most every 60 s.
    public static func names(of bundleID: String) -> [String] {
        names(of: bundleID, among: ApplicationCatalog.shared.candidates())
    }

    static func names(of bundleID: String, among apps: [AppCandidate]) -> [String] {
        apps.first { $0.bundleID?.lowercased() == bundleID.lowercased() }?.names ?? []
    }

    /// The app with exactly this name, capitals and accents aside, installed or running.
    public static func app(called name: String) -> (name: String, bundleID: String)? { app(called: name, among: ApplicationCatalog.shared.candidates()) }

    static func app(called name: String, among apps: [AppCandidate]) -> (name: String, bundleID: String)? {
        let wanted = AppResolver.normalize(name)
        for app in apps {
            if let bundleID = app.bundleID, let own = app.names.first(where: { AppResolver.normalize($0) == wanted }) { return (own, bundleID) }
        }
        return nil
    }

    /// From `InfoPlist.loctable` (Apple's apps) or `<language>.lproj/InfoPlist.strings`.
    static func translated(in app: URL) -> [String] {
        let resources = app.appendingPathComponent("Contents/Resources")
        let table = plist(resources.appendingPathComponent("InfoPlist.loctable"))
        return languages.compactMap { language in
            let texts = table?[language] as? [String: Any] ?? plist(resources.appendingPathComponent("\(language).lproj/InfoPlist.strings"))
            return (texts?["CFBundleDisplayName"] ?? texts?["CFBundleName"]) as? String
        }
    }

    private static func plist(_ file: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }
}
