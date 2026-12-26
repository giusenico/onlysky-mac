// OnlySkyContract — protocols implemented by Platform, Speech and Models, consumed by Core and Kit.
import Foundation

/// Reads the element table of the frontmost app (Accessibility).
public protocol UIReading: Sendable {
    func snapshot(maxElements: Int) async throws -> UISnapshot
}

/// Performs one action. `snapshot` is the table the action's `#N` ids refer to; the target is revalidated
/// against it before acting, returning `.staleTarget` if it changed.
public protocol UIActing: Sendable {
    func perform(_ action: Action, snapshot: UISnapshot?) async -> ActionOutcome
}

public protocol ScreenCapturing: Sendable {
    func captureFrame(maxLongEdge: Int) async throws -> CapturedFrame
}

/// Returns `true` once the screen stops changing, `false` on timeout.
public protocol ScreenSettling: Sendable {
    func waitForSettle(timeoutMs: Int) async -> Bool
}

/// How a wait for something to happen on screen ended.
public enum ScreenChange: Equatable, Sendable {
    /// The screen changed and then stopped changing.
    case changedAndSettled
    /// It changed (or never stopped changing) and was still moving at the timeout.
    case stillChanging
    /// Nothing changed until the timeout.
    case unchanged
    /// Frames could not be read (no Screen Recording permission, no display), or the caller was cancelled.
    case unavailable
}

/// Waits for the screen to change instead of for a fixed time. A cancelled caller returns at once.
public protocol ScreenChangeWaiting: Sendable {
    func waitForChange(timeoutMs: Int) async -> ScreenChange
    /// Waits only for the screen to be still for `ms`, whatever it has shown before: `.changedAndSettled` then, `.stillChanging` at
    /// the timeout.
    func waitForStillness(ms: Int, timeoutMs: Int) async -> ScreenChange
}

public protocol SpeechTranscribing: Sendable {
    func prepare() async throws
    /// `samples`: 16 kHz mono.
    func transcribe(samples: [Float]) async throws -> Transcript
}

public protocol SpeechSynthesizing: Sendable {
    func speak(_ text: String) async
    func stop()
}

/// Microphone: yields 16 kHz mono chunks until `stop()`.
public protocol AudioCapturing: AnyObject, Sendable {
    func start() throws -> AsyncStream<[Float]>
    func stop()
}

/// Global push-to-talk key, double Escape and real user activity.
public protocol InputMonitoring: AnyObject, Sendable {
    func start() throws -> AsyncStream<InputEvent>
    func stop()
}

/// Non-voice confirmation (a click on the panel's button approves, Esc denies). Voice never approves.
public protocol ConfirmationAsking: Sendable {
    func confirm(_ request: ConfirmationRequest) async -> ConfirmationReply
}

/// Only `approved` lets the action through; `unanswered` is nobody there, which is not the owner's no.
public enum ConfirmationReply: Equatable, Sendable {
    case approved, denied, unanswered
}

/// Keychain-backed secret storage.
public protocol SecretStoring: Sendable {
    func read(_ name: String) throws -> String?
    func write(_ name: String, value: String) throws
    func delete(_ name: String) throws
}

/// Decider: risk in 0...1 for an action (layer 3).
public protocol RiskScoring: Sendable {
    func risk(of action: Action, target: UIElement?, context: GateContext) async throws -> Double
}

/// Executor model: streams DSL lines as they complete.
public protocol ActionLineStreaming: Sendable {
    func lines(for turn: ExecutorTurn) -> AsyncThrowingStream<String, Error>
}

public protocol UsageReporting: Sendable {
    func record(_ usage: Usage)
}
