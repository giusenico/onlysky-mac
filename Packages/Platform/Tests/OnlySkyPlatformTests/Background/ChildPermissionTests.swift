// macOS gives a program the privacy permissions (Screen Recording, Accessibility, Microphone, files) of the
// process it holds responsible for it, which for a plain child is the app that started it. Background work
// runs a program found in the user's home folder: whoever can write there must not get OnlySky's permissions.
// These tests start `/bin/sleep`, nothing else.
import Darwin
import Foundation
import Testing
@testable import OnlySkyPlatform

@Suite struct ChildPermissionTests {
    private typealias ResponsibleFor = @convention(c) (pid_t) -> pid_t

    private static func responsible(for pid: pid_t) throws -> pid_t {
        let symbol = try #require(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid"))
        return unsafeBitCast(symbol, to: ResponsibleFor.self)(pid)
    }

    @Test func aChildAnswersForItself() throws {
        let request = ProcessLaunchRequest(executable: URL(fileURLWithPath: "/bin/sleep"), arguments: ["20"], environment: [:],
                                           workingDirectory: URL(fileURLWithPath: "/"))
        let child = try SpawnedProcess(request)
        defer { child.terminate() }
        #expect(try Self.responsible(for: child.pid) == child.pid)
    }

    @Test func withoutTheSystemCallNothingIsStarted() {
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        #expect(throws: ProcessLaunchError.self) { try SpawnedProcess.disclaim(&attributes, with: nil) }
    }
}
