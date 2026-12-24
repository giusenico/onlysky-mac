// OnlySkyModels — what each request to the API was, in numbers only: which model, how big, how long to each point, how many tokens, how it
// ended. Never a word of what was sent or answered. The journal keeps a turn's own (`JournalDetails.requests`).
import Foundation
import OnlySkyContract
import Synchronization

public struct RequestReport: Codable, Equatable, Sendable {
    public var model: String
    public var effort: String?
    /// The body sent, and how many pictures are in it.
    public var bytes = 0
    public var images = 0
    /// How many times it was sent.
    public var tries = 1
    /// Milliseconds from the (last) sending to the response's headers, to the first piece of the answer, to the first complete tool call and
    /// to the end; nil for what never came.
    public var headersMs: Int?
    public var firstMs: Int?
    public var callMs: Int?
    public var totalMs = 0
    public var input = 0
    public var cacheRead = 0
    public var cacheWrite = 0
    public var output = 0
    /// The API's stop reason, or the kind of failure (`cancelled`, `network`, `overloaded`…).
    public var end = ""

    public init(model: String, effort: String? = nil) {
        self.model = model
        self.effort = effort
    }

    static func kind(of error: Error) -> String {
        switch error as? ClaudeError {
        case .missingKey?: "no-key"
        case .unauthorized?: "unauthorized"
        case .rateLimited?: "rate-limited"
        case .overloaded?: "overloaded"
        case .http(let status)?, .api(let status, _, _)?: "http-\(status)"
        case .transport?: "network"
        case .malformedStream?: "cut"
        case nil: error is CancellationError ? "cancelled" : "error"
        }
    }
}

/// The last requests, in the order they ended. Thread-safe.
public final class RequestLog: Sendable {
    static let kept = 400
    private let state = Mutex<(reports: [RequestReport], dropped: Int)>(([], 0))

    public init() {}

    func add(_ report: RequestReport) {
        state.withLock {
            $0.reports.append(report)
            let extra = $0.reports.count - Self.kept
            if extra > 0 {
                $0.reports.removeFirst(extra)
                $0.dropped += extra
            }
        }
    }

    /// How many have ended so far: a point to look back to with `since`.
    public var count: Int { state.withLock { $0.dropped + $0.reports.count } }

    public func since(_ count: Int) -> [RequestReport] {
        state.withLock { Array($0.reports.dropFirst(max(0, count - $0.dropped))) }
    }
}

extension MessageRequest {
    var imageCount: Int {
        func count(_ value: JSONValue) -> Int {
            switch value {
            case .object(let fields): fields["type"] == "image" ? 1 : fields["content"].map(count) ?? 0
            case .array(let items): items.reduce(0) { $0 + count($1) }
            default: 0
            }
        }
        func count(_ block: ContentBlock) -> Int {
            switch block {
            case .image: 1
            case .toolResult(_, let content, _): content.reduce(0) { $0 + count($1) }
            case .raw(let value): count(value)
            case .text: 0
            }
        }
        return messages.reduce(0) { $0 + $1.content.reduce(0) { $0 + count($1) } }
    }
}
