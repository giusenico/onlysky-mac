// OnlySkyAppCore — how fast OnlySky moves: the pointer's way to a target, and nothing else. The checks before an action, the waits for the
// screen and the pauses an app needs to see a click or a drag are the same at every pace.
import Foundation
import OnlySkyCore
import OnlySkyPlatform

public enum ActingPace: String, CaseIterable, Identifiable, Sendable {
    case calm, standard, fast

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .calm: "Calma"
        case .standard: "Normale"
        case .fast: "Veloce"
        }
    }

    public var motion: PointerMotion {
        switch self {
        case .calm: .calm
        case .standard: .glide
        case .fast: .jump
        }
    }

    /// The pace after `command`, and the line that says so.
    public func applying(_ command: PaceCommand) -> (pace: ActingPace, said: String) {
        let pace: ActingPace = switch command {
        case .faster: self == .calm ? .standard : .fast
        case .slower: self == .fast ? .standard : .calm
        case .standard: .standard
        }
        return switch pace {
        case .calm: (pace, self == .calm ? "Vado già il più piano possibile." : "Vado più piano.")
        case .standard: (pace, "Velocità normale.")
        case .fast: (pace, self == .fast ? "Vado già alla velocità massima." : "Vado più veloce.")
        }
    }
}

/// The pace, read by the actor at each action, from any thread.
public final class PaceInUse: @unchecked Sendable {
    private let lock = NSLock()
    private var pace: ActingPace

    init(_ pace: ActingPace) { self.pace = pace }

    func set(_ pace: ActingPace) { lock.withLock { self.pace = pace } }

    public var motion: PointerMotion { lock.withLock { pace }.motion }
}
