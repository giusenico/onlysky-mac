// OnlySkyKit — the API rejected the key (HTTP 401): forget the key kept in memory, so a key replaced while
// the app runs (`onlysky key set`, the app's settings) is read from the store on the next request instead
// of failing until restart. Only requests that carried a key count: the connection prewarm sends none and
// its 401 means nothing.
import Foundation
import OnlySkyModels

struct KeyRejectionWatcher: HTTPStreaming {
    let base: any HTTPStreaming
    let forget: @Sendable () -> Void

    /// `forget`: drops the remembered key of the store the clients read (the composition passes it).
    init(_ base: any HTTPStreaming, forget: @escaping @Sendable () -> Void) {
        self.base = base
        self.forget = forget
    }

    func send(_ request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, Error>) {
        let (response, body) = try await base.send(request)
        if response.statusCode == 401, request.value(forHTTPHeaderField: "x-api-key") != nil { forget() }
        return (response, body)
    }
}
