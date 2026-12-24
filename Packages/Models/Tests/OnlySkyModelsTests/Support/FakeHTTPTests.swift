import Foundation
import Testing
@testable import OnlySkyModels

@Suite("The fake connection itself")
struct FakeHTTPTests {
    /// On a slow Mac a test can write before the code under test has sent its request: lost, it would wait for ever.
    @Test("what is written, and the end, before the request is sent arrive with it", .timeLimit(.minutes(1)))
    func writtenEarly() async throws {
        let http = FakeHTTP([.open("a")])
        http.write("b")
        http.finish("c")
        let (_, body) = try await http.send(URLRequest(url: URL(string: "https://example.com")!))
        let reading = Task { try await collect(body).map { String(decoding: $0, as: UTF8.self) } }
        let limit = Task { try? await Task.sleep(for: .seconds(3)); reading.cancel() }
        #expect(try await reading.value == ["a", "b", "c"])
        limit.cancel()
    }
}
