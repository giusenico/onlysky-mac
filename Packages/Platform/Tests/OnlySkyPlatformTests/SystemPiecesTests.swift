// Pure pieces around system services: audio chunking, permissions mapping, the `claude` locator,
// and the Keychain round trip (the only test here that touches a real system service).
import AVFoundation
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("SampleChunker")
struct SampleChunkerTests {
    @Test("emits fixed 40 ms chunks (640 samples at 16 kHz) and keeps the remainder")
    func chunks() throws {
        #expect(MicrophoneCapture.chunkSamples == 640)
        var chunker = SampleChunker(chunkSize: 640)
        let first = chunker.append([Float](repeating: 1, count: 1000))
        #expect(first.map(\.count) == [640])
        let second = chunker.append([Float](repeating: 2, count: 300))
        try #require(second.map(\.count) == [640])
        #expect(second[0].prefix(360).allSatisfy { $0 == 1 })
        #expect(second[0].suffix(280).allSatisfy { $0 == 2 })
        #expect(chunker.flush() == [Float](repeating: 2, count: 20))
        #expect(chunker.flush() == nil)
    }

    @Test("a large block yields several chunks in order")
    func manyChunks() {
        var chunker = SampleChunker(chunkSize: 4)
        let chunks = chunker.append((0..<10).map(Float.init))
        #expect(chunks == [[0, 1, 2, 3], [4, 5, 6, 7]])
        #expect(chunker.flush() == [8, 9])
    }
}

@Suite("Permissions")
struct PermissionsTests {
    @Test("check-only booleans map to granted / notGranted")
    func booleans() {
        #expect(Permissions.state(trusted: true) == .granted)
        #expect(Permissions.state(trusted: false) == .notGranted)
    }

    @Test("microphone authorization maps one to one")
    func microphone() {
        #expect(Permissions.state(microphone: .authorized) == .granted)
        #expect(Permissions.state(microphone: .notDetermined) == .notDetermined)
        #expect(Permissions.state(microphone: .denied) == .denied)
        #expect(Permissions.state(microphone: .restricted) == .restricted)
    }

    @Test("allRequiredGranted needs accessibility, screen recording and microphone")
    func allRequired() {
        let all = PermissionStatus(accessibility: .granted, screenRecording: .granted, microphone: .granted, inputMonitoring: .notGranted)
        let missing = PermissionStatus(accessibility: .granted, screenRecording: .notGranted, microphone: .granted, inputMonitoring: .granted)
        #expect(all.allRequiredGranted)
        #expect(!missing.allRequiredGranted)
    }

    @Test("each permission links to its System Settings pane")
    func settingsURLs() {
        #expect(PermissionKind.accessibility.settingsURL.absoluteString.hasSuffix("Privacy_Accessibility"))
        #expect(PermissionKind.screenRecording.settingsURL.absoluteString.hasSuffix("Privacy_ScreenCapture"))
        #expect(PermissionKind.microphone.settingsURL.absoluteString.hasSuffix("Privacy_Microphone"))
        #expect(PermissionKind.inputMonitoring.settingsURL.absoluteString.hasSuffix("Privacy_ListenEvent"))
    }

    @Test("status() answers using check-only calls")
    func liveStatus() {
        // AXIsProcessTrusted, CGPreflight…Access and AVCaptureDevice.authorizationStatus never prompt.
        let status = Permissions.status()
        #expect(PermissionState.allCases.contains(status.accessibility))
        #expect(PermissionState.allCases.contains(status.microphone))
    }
}

@Suite("ClaudeBinaryLocator")
struct ClaudeBinaryLocatorTests {
    let home = "/Users/test"

    func locate(path: String?, executables: Set<String>, directories: Set<String> = []) -> URL? {
        ClaudeBinaryLocator.locate(
            path: path,
            home: home,
            trustedExecutable: { executables.contains($0) && !directories.contains($0) ? $0 : nil }
        )
    }

    @Test("relative and empty PATH entries are never searched (no ./claude from the current directory)")
    func relativeEntries() {
        var asked: [String] = []
        let found = ClaudeBinaryLocator.locate(path: ".:bin::./tools:/a", home: home) { candidate in
            asked.append(candidate)
            return candidate == "/a/claude" || !candidate.hasPrefix("/") ? candidate : nil
        }
        #expect(found?.path == "/a/claude")
        #expect(asked.allSatisfy { $0.hasPrefix("/") })
    }

    @Test("the URL returned is the trusted, resolved path")
    func resolvedPath() {
        let found = locate(path: "/a", executables: ["/a/claude"])
        #expect(found?.path == "/a/claude")
        let resolved = ClaudeBinaryLocator.locate(path: "/a", home: home) { $0 == "/a/claude" ? "/real/claude-2.0" : nil }
        #expect(resolved?.path == "/real/claude-2.0")
    }

    @Test("PATH entries are searched first, in order")
    func pathFirst() {
        let found = locate(path: "/usr/bin:/custom/bin:/other/bin",
                           executables: ["/custom/bin/claude", "/other/bin/claude", "/opt/homebrew/bin/claude"])
        #expect(found?.path == "/custom/bin/claude")
    }

    @Test("without PATH (app launched from Finder) well-known locations are used")
    func wellKnown() {
        #expect(locate(path: nil, executables: ["/Users/test/.local/bin/claude"])?.path == "/Users/test/.local/bin/claude")
        #expect(locate(path: "/usr/bin:/bin", executables: ["/opt/homebrew/bin/claude"])?.path == "/opt/homebrew/bin/claude")
        #expect(locate(path: "", executables: ["/usr/local/bin/claude"])?.path == "/usr/local/bin/claude")
    }

    @Test("directories and missing files are skipped")
    func skipsDirectories() {
        let found = locate(path: "/a:/b", executables: ["/a/claude", "/b/claude"], directories: ["/a/claude"])
        #expect(found?.path == "/b/claude")
        #expect(locate(path: "/a", executables: []) == nil)
    }

    @Test("the real lookup does not crash")
    func live() {
        _ = ClaudeBinaryLocator.locate()
    }
}

@Suite("KeychainStore", .serialized)
struct KeychainStoreTests {
    @Test("uses the service the doctor command checks")
    func service() {
        #expect(KeychainStore.defaultService == "local.onlysky")
        #expect(KeychainStore().service == "local.onlysky")
    }

    @Test("write, read, overwrite and delete a throwaway secret", .enabled(if: ProcessInfo.processInfo.environment["ONLYSKY_PLATFORM_E2E"] == "1", "writes a throwaway item to the real Keychain"))
    func roundTrip() throws {
        let store = KeychainStore()
        let account = "onlysky-test-\(UUID().uuidString)"
        defer { try? store.delete(account) }

        #expect(try store.read(account) == nil)
        try store.write(account, value: "valore-di-prova-1")
        #expect(try store.read(account) == "valore-di-prova-1")
        try store.write(account, value: "valore-di-prova-2")
        #expect(try store.read(account) == "valore-di-prova-2")
        try store.delete(account)
        #expect(try store.read(account) == nil)
        try store.delete(account) // deleting a missing item is not an error
    }

    @Test("contains reports presence without reading the secret", .enabled(if: ProcessInfo.processInfo.environment["ONLYSKY_PLATFORM_E2E"] == "1", "writes a throwaway item to the real Keychain"))
    func contains() throws {
        let store = KeychainStore()
        let account = "onlysky-test-\(UUID().uuidString)"
        defer { try? store.delete(account) }

        #expect(!store.contains(account))
        try store.write(account, value: "valore-di-prova")
        #expect(store.contains(account))
        try store.delete(account)
        #expect(!store.contains(account))
    }

    @Test("errors never include the secret value")
    func errorDescription() {
        let error = KeychainError(operation: "write", status: -25300)
        #expect(error.errorDescription?.contains("write") == true)
        #expect(error.errorDescription?.contains("-25300") == true)
    }
}
