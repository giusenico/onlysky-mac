import Foundation
import Testing
@testable import OnlySkySpeech

@Suite("VoiceprintStore (temporary folder)")
struct VoiceprintStoreTests {
    /// A folder of its own for every test, removed at the end.
    private final class Folder {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("onlysky-voiceprint-\(UUID().uuidString)", isDirectory: true)
        init() { try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        deinit { try? FileManager.default.removeItem(at: url) }
        var file: URL { url.appendingPathComponent("voice.json") }
        var contents: [String] { (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? [] }
    }

    private func permissions(_ url: URL) throws -> Int {
        try #require(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    @Test("no file, no voice; what is saved is loaded back; one file only")
    func roundTrip() throws {
        let folder = Folder()
        let store = VoiceprintStore(url: folder.file)
        #expect(store.load() == nil)
        let owner = FakeVoices.owner()
        try store.save(owner)
        #expect(store.load() == owner)
        #expect(VoiceprintStore(url: folder.file).load() == owner)
        #expect(folder.contents == ["voice.json"])
    }

    @Test("only this user can read it, also after replacing a file anyone could read")
    func permissions() throws {
        let folder = Folder()
        try Data("x".utf8).write(to: folder.file)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: folder.file.path)
        let store = VoiceprintStore(url: folder.file)
        try store.save(FakeVoices.owner())
        #expect(try permissions(folder.file) == 0o600)
        // A file whose permissions were loosened (a restored copy) is closed again when it is read.
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: folder.file.path)
        #expect(store.load() != nil)
        #expect(try permissions(folder.file) == 0o600)
    }

    @Test("it stays on this Mac: left out of backups")
    func notBackedUp() throws {
        let folder = Folder()
        try VoiceprintStore(url: folder.file).save(FakeVoices.owner())
        let values = try folder.file.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    @Test("a missing folder is made, readable by this user only")
    func makesFolder() throws {
        let folder = Folder()
        let inner = folder.url.appendingPathComponent("Voice", isDirectory: true)
        let store = VoiceprintStore(url: inner.appendingPathComponent("voice.json"))
        try store.save(FakeVoices.owner())
        #expect(store.load() != nil)
        #expect(try permissions(inner) == 0o700)
    }

    @Test("a damaged file is no voice learned, is left alone, and can be replaced")
    func damaged() throws {
        let folder = Folder()
        let store = VoiceprintStore(url: folder.file)
        try store.save(FakeVoices.owner())
        let good = try Data(contentsOf: folder.file)
        let damaged = [
            Data(), Data("{".utf8), Data("[]".utf8), Data("null".utf8), good.prefix(good.count / 2), Data([0xFF, 0xFE, 0x00]),
            Data(#"{"version":1}"#.utf8), Data(#"{"version":"1"}"#.utf8), Data(repeating: 0x20, count: 2_000_000),
        ]
        for data in damaged {
            try data.write(to: folder.file)
            #expect(store.load() == nil)
            #expect(try Data(contentsOf: folder.file) == data)
        }
        try store.save(FakeVoices.owner())
        #expect(store.load() != nil)
    }

    @Test("a file from a future version, or for another model, is no voice learned")
    func futureVersion() throws {
        let folder = Folder()
        let store = VoiceprintStore(url: folder.file)
        try store.save(FakeVoices.owner())
        let saved = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: folder.file)) as? [String: Any])
        #expect(saved["version"] as? Int == 1)
        for (key, value) in [("version", 2 as Any), ("version", 0), ("model", "wespeaker")] {
            var changed = saved
            changed[key] = value
            try JSONSerialization.data(withJSONObject: changed).write(to: folder.file)
            #expect(store.load() == nil, "\(key) \(value)")
        }
        try Data(#"{"version":2,"voices":["anything","new"]}"#.utf8).write(to: folder.file)
        #expect(store.load() == nil)
    }

    @Test("numbers out of range in the file are no voice learned")
    func senselessAgreement() throws {
        let folder = Folder()
        let store = VoiceprintStore(url: folder.file)
        try store.save(FakeVoices.owner())
        var saved = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: folder.file)) as? [String: Any])
        var voice = try #require(saved["voice"] as? [String: Any])
        voice["agreement"] = 7
        saved["voice"] = voice
        try JSONSerialization.data(withJSONObject: saved).write(to: folder.file)
        #expect(store.load() == nil)
    }

    @Test("deleting removes the file and anything an interrupted save left; deleting nothing is fine")
    func delete() throws {
        let folder = Folder()
        let store = VoiceprintStore(url: folder.file)
        try store.delete()
        try store.save(FakeVoices.owner())
        try Data("half".utf8).write(to: store.temporaryURL)
        try store.delete()
        #expect(folder.contents.isEmpty)
        #expect(store.load() == nil)
    }

    @Test("a failed save keeps the voice already learned, leaves nothing behind, and its error shows no print")
    func failedSave() throws {
        let folder = Folder()
        let store = VoiceprintStore(url: folder.file)
        let owner = FakeVoices.owner()
        try store.save(owner)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.url.path) }
        do {
            try store.save(FakeVoices.owner(likeness: 0.9))
            Issue.record("saved in a folder that cannot be written")
        } catch {
            #expect(error as? VoiceprintStoreError == .cannotWrite)
            #expect(error.localizedDescription == "non riesco a salvare la voce su questo Mac")
        }
        #expect(store.load() == owner)
        #expect(folder.contents == ["voice.json"])
    }

    @Test("a link in place of the file is replaced, not followed")
    func link() throws {
        let folder = Folder()
        let elsewhere = folder.url.appendingPathComponent("elsewhere.txt")
        try Data("mine".utf8).write(to: elsewhere)
        try FileManager.default.createSymbolicLink(at: folder.file, withDestinationURL: elsewhere)
        try VoiceprintStore(url: folder.file).save(FakeVoices.owner())
        #expect(try Data(contentsOf: elsewhere) == Data("mine".utf8))
        #expect(VoiceprintStore(url: folder.file).load() != nil)
    }

    @Test("saves at the same time leave one whole file")
    func concurrentSaves() async throws {
        let folder = Folder()
        let file = folder.file
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<20 { group.addTask { try? VoiceprintStore(url: file).save(FakeVoices.owner()) } }
        }
        #expect(VoiceprintStore(url: file).load() == FakeVoices.owner())
        #expect(folder.contents == ["voice.json"])
    }
}
