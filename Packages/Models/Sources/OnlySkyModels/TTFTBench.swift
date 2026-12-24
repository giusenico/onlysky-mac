// OnlySkyModels — time to first token: small sequential streaming requests that share the
// executor's cached system prefix (~1k tokens), timed from request start to the first text delta.
import Foundation
import OnlySkyContract

public enum TTFTBenchError: Error, Equatable {
    case invalidSampleCount
    /// A sample ended without any text (refusal, or `max_tokens` spent before the answer).
    case noTextReceived
}

public struct TTFTBench: Sendable {
    static let maxTokensWithoutThinking = 16
    /// For models that may think before their first word: thinking counts toward the limit.
    static let maxTokensWithThinking = 1_024
    static let utterance = "scroll down"

    private let client: ClaudeClient
    private let now: @Sendable () -> UInt64

    /// - Parameter now: monotonic clock in nanoseconds (injected by tests).
    public init(client: ClaudeClient, now: @escaping @Sendable () -> UInt64 = { DispatchTime.now().uptimeNanoseconds }) {
        self.client = client
        self.now = now
    }

    /// Runs `samples` requests one after the other and returns the median and 95th percentile of the
    /// time to first token, in milliseconds (nearest-rank). The first sample usually writes the cache;
    /// the rest read it.
    public func run(model: String, samples: Int) async throws -> (p50: Double, p95: Double) {
        guard samples > 0 else { throw TTFTBenchError.invalidSampleCount }
        let request = Self.request(model: model)
        var times: [Double] = []
        for _ in 0..<samples {
            let start = now()
            var first: UInt64?
            for try await event in client.stream(request) {
                if first == nil, case .textDelta = event { first = now() }
                // Keep reading to the end so usage is recorded and the connection is left clean.
            }
            guard let first else { throw TTFTBenchError.noTextReceived }
            times.append(Double(first &- start) / 1_000_000)
        }
        let sorted = times.sorted()
        return (Self.percentile(sorted, 0.50), Self.percentile(sorted, 0.95))
    }

    /// A tiny fixed screen: the user turn stays short, the cached prefix carries the bulk.
    static let turn = ExecutorTurn(
        utterance: utterance,
        snapshot: UISnapshot(
            appName: "Finder",
            bundleID: "com.apple.finder",
            windowTitle: "Documents",
            elements: [
                UIElement(
                    id: 1, role: "AXScrollArea", label: "Files", value: nil,
                    frame: CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: 800, height: 600)),
                    enabled: true, focused: true, secure: false
                ),
            ],
            takenAt: Date(timeIntervalSince1970: 0)
        ),
        recentActions: []
    )

    static func request(model: String) -> MessageRequest {
        let profile = LatencyProfile.lowest(for: model)
        return MessageRequest(
            model: model,
            maxTokens: profile.answersWithoutThinking ? maxTokensWithoutThinking : maxTokensWithThinking,
            system: [.init(PromptBuilder.executorSystem(), cacheBreakpoint: true)],
            messages: [.user(PromptBuilder.executorUser(turn))],
            effort: profile.effort,
            thinking: profile.thinking
        )
    }

    /// Nearest-rank percentile of an ascending, non-empty array.
    static func percentile(_ sorted: [Double], _ p: Double) -> Double {
        let rank = Int((p * Double(sorted.count)).rounded(.up))
        return sorted[min(max(rank, 1), sorted.count) - 1]
    }
}
