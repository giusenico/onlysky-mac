// OnlySkyAppCore — how fast OnlySky moves: the pointer's way to a target, and nothing else. The checks before an action, the waits for the
// screen and the pauses an app needs to see a click or a drag are the same at every pace.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform

public enum ActingPace: String, CaseIterable, Identifiable, Sendable {
    case calm, standard, fast

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .calm: tr("Calma", "Slow")
        case .standard: tr("Normale", "Normal")
        case .fast: tr("Veloce", "Fast")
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
        case .calm: (pace, self == .calm ? tr("Vado già il più piano possibile.", "I’m already going as slowly as I can.") : tr(
            "Vado più piano.",
            "I’ll go slower."
        ))
        case .standard: (pace, tr("Velocità normale.", "Normal speed."))
        case .fast: (pace, self == .fast ? tr("Vado già alla velocità massima.", "I’m already going as fast as I can.") : tr(
            "Vado più veloce.",
            "I’ll go faster."
        ))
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
