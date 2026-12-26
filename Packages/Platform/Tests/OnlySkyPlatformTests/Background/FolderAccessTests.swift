import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("Where a folder the owner names is")
struct FolderAccessTests {
    /// A home folder of the test's own.
    private func withHome(_ body: (URL, FolderAccess) throws -> Void) throws {
        let home = URL(fileURLWithPath: FileManager.default.temporaryDirectory.path).appendingPathComponent("OnlySkyHome-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: home) }
        for path in ["Documents/Vacanze/2024", "Documents/.nascosta", "Documents/Gioco.app/Contents", "Documents/Vacanze/2024/Mare", "Library/Mobile Documents", "Downloads"] {
            try FileManager.default.createDirectory(at: home.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        try Data().write(to: home.appendingPathComponent("Documents/nota.txt"))
        try FileManager.default.createSymbolicLink(atPath: home.appendingPathComponent("Documents/Libreria").path, withDestinationPath: "../Library")
        try body(home, FolderAccess(home: home) { home.appendingPathComponent([.documents: "Documents", .downloads: "Downloads", .desktop: "Desktop", .music: "Musica", .pictures: "."][$0] ?? "Movies") })
    }

    @Test("the folders inside one: no files, nothing hidden, no app, no link")
    func names() throws {
        try withHome { _, access in
            #expect(access.names(in: NamedFolder(.documents)) == ["Vacanze"])
            #expect(access.names(in: NamedFolder(.documents, ["Vacanze"])) == ["2024"])
            #expect(access.names(in: NamedFolder(.downloads)).isEmpty)
            #expect(access.names(in: NamedFolder(.desktop)).isEmpty)
        }
    }

    @Test("a folder is where its name says, and nowhere else")
    func url() throws {
        try withHome { home, access in
            let real = home.resolvingSymlinksInPath().path
            #expect(access.url(of: NamedFolder(.documents))?.path.hasSuffix("/Documents") == true)
            #expect(access.url(of: NamedFolder(.documents, ["Vacanze", "2024"]))?.resolvingSymlinksInPath().path == real + "/Documents/Vacanze/2024")
            for path in [["Manca"], ["nota.txt"], [".nascosta"], ["Gioco.app"], ["Libreria"], [".."], ["../Library"], ["Vacanze/2024"], [""]] {
                #expect(access.url(of: NamedFolder(.documents, path)) == nil, "\(path)")
            }
        }
    }

    @Test("a place that is the home folder, the Library or outside is none")
    func places() throws {
        try withHome { home, access in
            #expect(access.url(of: NamedFolder(.pictures)) == nil)
            try FileManager.default.createSymbolicLink(at: home.appendingPathComponent("Musica"), withDestinationURL: home.appendingPathComponent("Library"))
            #expect(access.url(of: NamedFolder(.music)) == nil)
            try FileManager.default.createSymbolicLink(atPath: home.appendingPathComponent("Movies").path, withDestinationPath: "/private/tmp")
            #expect(access.url(of: NamedFolder(.movies)) == nil && access.names(in: NamedFolder(.movies)).isEmpty)
        }
    }
}
