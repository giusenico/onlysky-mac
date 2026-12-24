import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("An app that is not there")
struct MissingAppTests {
    @Test("Its answer is told from every other failure")
    func answer() {
        #expect(MissingApp.outcome("Zefiro") == .failed("app non trovata: Zefiro"))
        #expect(MissingApp.isAnswer(MissingApp.outcome("Zefiro")))
        #expect(!MissingApp.isAnswer(.ok))
        #expect(!MissingApp.isAnswer(.staleTarget))
        #expect(!MissingApp.isAnswer(.failed("impossibile aprire: Zefiro")))
    }
}
