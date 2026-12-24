// Where the speech models come from, and that fixing it takes from nobody the ones they have. A model made here, in a temporary folder:
// never FluidAudio's own, and no network (`ModelHub.offlineMode` turns every request into an error).
import CoreML
import FluidAudio
import Foundation
import Testing
@testable import OnlySkySpeech

/// Serialized: FluidAudio keeps the revisions and its offline mode in globals, that no other test uses.
@Suite("Speech models: one host, fixed revisions, and the copy on disk is kept", .serialized)
struct ModelSourceTests {
    init() { ModelSource.pin() }

    @Test("every repository we download from is asked for one commit, at Hugging Face, whatever the environment says")
    func pinned() throws {
        #expect(ModelRegistry.baseURL == "https://huggingface.co")
        for repo in [Repo.parakeetV3, .vad, .campPlus, .kokoroAne, .kokoro] {
            let revision = try #require(ModelRegistry.revisionOverrides[repo.remotePath], "\(repo.remotePath) is not pinned")
            #expect(revision.wholeMatch(of: #/[0-9a-f]{40}/#) != nil)
        }
        #expect(ModelRegistry.revisionOverrides == ModelSource.revisions)
    }

    @Test("the Parakeet people already have, downloaded before the revisions were fixed, loads from disk: no request, no file touched")
    func keepsWhatIsThere() async throws {
        let folder = try await cachedParakeet()
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        let before = try files(in: folder)
        ModelHub.offlineMode = true
        defer { ModelHub.offlineMode = false }

        // FluidAudio alone takes it for another model, and would go and ask the network.
        await #expect(throws: DownloadError.self) { try await AsrModels.download(to: folder, version: .v3) }
        // We do not.
        let engine = FluidParakeetEngine(load: FluidParakeetEngine.load(folder: folder))
        try await engine.prepare()
        #expect(engine.isPrepared)
        #expect(try files(in: folder) == before)
    }

    @Test("a copy that does not load is replaced through the network; without one, it is an error and stays where it is")
    func brokenCopy() async throws {
        let folder = try await cachedParakeet()
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        try Data("{}".utf8).write(to: folder.appendingPathComponent("parakeet_vocab.json"))
        let before = try files(in: folder)
        ModelHub.offlineMode = true
        defer { ModelHub.offlineMode = false }

        let engine = FluidParakeetEngine(load: FluidParakeetEngine.load(folder: folder))
        await #expect(throws: DownloadError.self) { try await engine.prepare() }
        #expect(!engine.isPrepared)
        #expect(try files(in: folder) == before)
    }

    @Test("with nothing on disk, it is downloaded")
    func missing() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("onlysky-parakeet-\(UUID().uuidString)/parakeet-tdt-0.6b-v3")
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        ModelHub.offlineMode = true
        defer { ModelHub.offlineMode = false }
        await #expect(throws: DownloadError.self) { try await FluidParakeetEngine(load: FluidParakeetEngine.load(folder: folder)).prepare() }
    }

    /// A folder as FluidAudio fills it from `main`: the four bundles and the vocabulary, with no revision written. The bundles are the
    /// smallest model Core ML has, one that gives back its input.
    private func cachedParakeet() async throws -> URL {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent("onlysky-parakeet-\(UUID().uuidString)/parakeet-tdt-0.6b-v3")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)

        func field(_ number: Int, _ content: [UInt8]) -> [UInt8] {
            let key = number << 3 | 2
            return (key < 128 ? [UInt8(key)] : [UInt8(key & 127 | 128), UInt8(key >> 7)]) + [UInt8(content.count)] + content
        }
        func number(named name: String) -> [UInt8] { field(1, Array(name.utf8)) + field(3, field(2, [])) }
        let source = folder.deletingLastPathComponent().appendingPathComponent("identity.mlmodel")
        try Data([8, 1] + field(2, field(1, number(named: "x")) + field(10, number(named: "x"))) + field(900, [])).write(to: source)
        let compiled = try await MLModel.compileModel(at: source)
        defer { try? files.removeItem(at: compiled) }

        for name in ["Preprocessor", "Encoder", "Decoder", "JointDecisionv3"] {
            let bundle = folder.appendingPathComponent("\(name).mlmodelc")
            try files.copyItem(at: compiled, to: bundle)
            let program = bundle.appendingPathComponent("model.mil")
            if !files.fileExists(atPath: program.path) { try Data("{}".utf8).write(to: program) }
        }
        let vocabulary = Dictionary(uniqueKeysWithValues: (0..<8_192).map { ("\($0)", "t\($0)") })
        try JSONEncoder().encode(vocabulary).write(to: folder.appendingPathComponent("parakeet_vocab.json"))
        #expect(AsrModels.modelsExist(at: folder, version: .v3))
        return folder
    }

    private func files(in folder: URL) throws -> [String: Data] {
        var found: [String: Data] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path) {
            found[path] = FileManager.default.contents(atPath: folder.appendingPathComponent(path).path) ?? Data()
        }
        return found
    }
}
