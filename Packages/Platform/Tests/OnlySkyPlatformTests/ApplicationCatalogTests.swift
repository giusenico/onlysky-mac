// Finding installed applications on disk, on temporary folders with made-up bundles; and one read-only
// look at the real folders. Nothing is launched.
import Foundation
import Testing
@testable import OnlySkyPlatform

@Suite("ApplicationCatalog scan")
struct ApplicationCatalogScanTests {
    /// A throwaway folder standing for /Applications, with another outside it.
    final class Folders {
        let root: URL
        var applications: URL { root.appendingPathComponent("Applications") }
        var elsewhere: URL { root.appendingPathComponent("Cryptex/Applications") }

        init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("onlysky-catalog-\(UUID().uuidString)")
            for folder in [applications, elsewhere] {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
        }

        deinit { try? FileManager.default.removeItem(at: root) }

        @discardableResult
        func makeApp(_ name: String, in folder: URL, bundleID: String) throws -> URL {
            let app = folder.appendingPathComponent(name)
            let contents = app.appendingPathComponent("Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let info: [String: String] = ["CFBundleIdentifier": bundleID, "CFBundlePackageType": "APPL"]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: contents.appendingPathComponent("Info.plist"))
            return app
        }

        func hide(_ url: URL) throws {
            // The flag of the item itself, never of what a link points to.
            try #require(lchflags(url.path, UInt32(UF_HIDDEN)) == 0)
        }

        func scan(_ roots: [URL]? = nil, extras: [URL] = []) -> [AppCandidate] {
            ApplicationCatalog.scan(roots: roots ?? [applications], extras: extras)
        }
    }

    @Test("a hidden link to an app elsewhere is found, as Safari's on macOS 27, at the link's own place")
    func hiddenLink() throws {
        let folders = try Folders()
        let real = try folders.makeApp("Browser.app", in: folders.elsewhere, bundleID: "com.example.browser")
        let link = folders.applications.appendingPathComponent("Browser.app")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "../Cryptex/Applications/Browser.app")
        try folders.hide(link)
        #expect(try link.resourceValues(forKeys: [.isHiddenKey]).isHidden == true)

        let found = folders.scan()
        #expect(found.map(\.bundleID) == ["com.example.browser"])
        // The link, not what it points to (the temporary folder itself may be listed under /private).
        #expect(found.first?.url?.path.hasSuffix(link.path) == true)
        #expect(AppResolver.resolve("browser", among: found)?.bundleID == "com.example.browser")
        // The same app reached twice, through the link and at its own place, is listed once.
        #expect(folders.scan([folders.applications, folders.elsewhere], extras: [real]).count == 1)
    }

    @Test("a hidden app bundle is found; names starting with a dot, broken links and hidden folders are not")
    func hiddenItems() throws {
        let folders = try Folders()
        try folders.hide(folders.makeApp("Nascosta.app", in: folders.applications, bundleID: "com.example.hidden"))
        try folders.makeApp(".Bozza.app", in: folders.applications, bundleID: "com.example.dot")
        try FileManager.default.createSymbolicLink(
            atPath: folders.applications.appendingPathComponent("Rotta.app").path, withDestinationPath: "/nonexistent/Rotta.app")
        for name in [".cache", "Riservata"] {
            let folder = folders.applications.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try folders.makeApp("Dentro.app", in: folder, bundleID: "com.example.inside")
        }
        try folders.hide(folders.applications.appendingPathComponent("Riservata"))
        #expect(folders.scan().map(\.bundleID) == ["com.example.hidden"])
    }

    @Test("ordinary apps, one level of subfolders and the extras are found as before")
    func ordinary() throws {
        let folders = try Folders()
        try folders.makeApp("Note.app", in: folders.applications, bundleID: "com.example.note")
        let utilities = folders.applications.appendingPathComponent("Utility")
        try FileManager.default.createDirectory(at: utilities.appendingPathComponent("Altro"), withIntermediateDirectories: true)
        try folders.makeApp("Terminale.app", in: utilities, bundleID: "com.example.terminal")
        try folders.makeApp("Troppo.app", in: utilities.appendingPathComponent("Altro"), bundleID: "com.example.deep")
        let finder = try folders.makeApp("Finder.app", in: folders.elsewhere, bundleID: "com.example.finder")
        let found = folders.scan([folders.applications, folders.root.appendingPathComponent("Assente")], extras: [finder])
        #expect(Set(found.compactMap(\.bundleID)) == ["com.example.note", "com.example.terminal", "com.example.finder"])
        #expect(found.last?.bundleID == "com.example.finder")
    }

    @Test("an app is found by its Italian and its English name, whatever language the Mac is in")
    func translatedNames() throws {
        let folders = try Folders()
        func resources(_ app: URL, _ path: String, _ plist: [String: Any]) throws {
            let file = app.appendingPathComponent("Contents/Resources/\(path)")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0).write(to: file)
        }
        let chess = try folders.makeApp("Chess.app", in: folders.applications, bundleID: "com.example.chess")
        try resources(chess, "InfoPlist.loctable", ["it": ["CFBundleDisplayName": "Scacchi"], "en": ["CFBundleName": "Chess"], "fr": ["CFBundleName": "Échecs"]])
        let weather = try folders.makeApp("Weather.app", in: folders.applications, bundleID: "com.example.weather")
        try resources(weather, "it.lproj/InfoPlist.strings", ["CFBundleName": "Meteo"])
        try folders.makeApp("Plain.app", in: folders.applications, bundleID: "com.example.plain")

        let found = folders.scan()
        #expect(AppResolver.resolve("scacchi", among: found)?.bundleID == "com.example.chess")
        #expect(AppResolver.resolve("meteo", among: found)?.bundleID == "com.example.weather")
        #expect(found.first { $0.bundleID == "com.example.chess" }?.names.first == "Chess")
        #expect(AppNames.names(of: "com.example.CHESS", among: found) == ["Chess", "Scacchi"])
        #expect(AppNames.names(of: "com.example.other", among: found).isEmpty)
        #expect(AppNames.app(called: "scacchi", among: found)?.bundleID == "com.example.chess" && AppNames.app(called: "PLAIN", among: found)?.name == "Plain")
        #expect(AppNames.app(called: "sca", among: found) == nil)
    }

    @Test("Safari is found where this Mac has it", .enabled(if: FileManager.default.fileExists(atPath: "/Applications/Safari.app")))
    func safari() throws {
        // The scan alone: a running Safari must not hide a scan that misses it.
        let safari = try #require(AppResolver.resolve("Safari", among: ApplicationCatalog.scan()))
        #expect(safari.bundleID == "com.apple.Safari")
        #expect(safari.url != nil)
    }
}
