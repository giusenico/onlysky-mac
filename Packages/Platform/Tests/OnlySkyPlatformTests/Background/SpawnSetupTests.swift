// Pure parts of the system launcher only: no test ever spawns a process (the launch itself, FD_CLOEXEC
// and the process-group signals are on the live-test list).
import Darwin
import Foundation
import Testing
@testable import OnlySkyPlatform

@Suite("System launcher: setup checks")
struct SpawnSetupTests {
    @Test("a zero return code passes")
    func success() throws {
        try SpawnedProcess.check(0, "posix_spawn_file_actions_adddup2")
    }

    @Test("a non-zero return code fails the launch with a readable error naming the step and the code")
    func failure() {
        #expect(throws: ProcessLaunchError.setupFailed(step: "posix_spawn_file_actions_addchdir", code: ENOENT)) {
            try SpawnedProcess.check(ENOENT, "posix_spawn_file_actions_addchdir")
        }
        let text = ProcessLaunchError.setupFailed(step: "fcntl(FD_CLOEXEC)", code: EBADF).description
        #expect(text.contains("fcntl(FD_CLOEXEC)"))
        #expect(text.contains("\(EBADF)"))
    }

    @Test("every launch error reads as a sentence, not an enum dump")
    func descriptions() {
        for error in [ProcessLaunchError.pipeFailed(EMFILE), .spawnFailed(ENOEXEC), .setupFailed(step: "x", code: 1)] {
            #expect(!error.description.isEmpty)
            #expect(!error.description.contains("ProcessLaunchError"))
        }
    }
}
