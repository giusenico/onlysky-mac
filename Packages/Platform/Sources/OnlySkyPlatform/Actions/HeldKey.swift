// A key kept down for a while, as a finger would, and always released.
import CoreGraphics
import Foundation
import OnlySkyContract

/// One synthetic key event, as posted (`EventPoster.makeEvent`).
struct KeyEvent: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case down, up
        /// What the keyboard sends while a key stays down.
        case again
    }

    var kind: Kind
    var code: CGKeyCode
    /// Event flags, never keys of their own.
    var modifiers: Set<Modifier>
}

enum HeldKey {
    /// As a keyboard with ordinary settings: the first repeat after a while, then many a second.
    static let firstRepeatMs = 320.0
    static let repeatMs = 40.0
}

extension ActionPerformer {
    /// An up that could not be posted: the key may still be down.
    static var keyNotReleased: ActionOutcome {
        .failed(tr("rilascio del tasto non riuscito: potrebbe essere ancora premuto (premilo e rilascialo)",
            "the key was not released: it may still be held down (press and release it)"))
    }

    /// The key goes down, repeats as a keyboard's does, and comes up after `ms` (at most `GestureLimits.maxKeyHoldMs`). Secure input, the
    /// frontmost app and cancellation are checked before it goes down and all the while: any of them lets it go at once.
    func holdKey(_ chord: KeyChord, ms: Int, snapshot: UISnapshot?) async -> ActionOutcome {
        guard ms > 0 else { return undone(tr("durata non valida: \(ms) ms", "invalid duration: \(ms) ms")) }
        guard environment.canPostEvents() else { return Self.noPostingPermission }
        guard let key = await layoutKey(of: chord) else { return undone(tr("tasto sconosciuto: \(chord.key)", "unknown key: \(chord.key)")) }
        if let blocked = inputGate(snapshot) { return blocked }
        let modifiers = chord.modifiers.union(key.modifiers)
        func post(_ kind: KeyEvent.Kind) async -> Bool { await environment.postKey(KeyEvent(kind: kind, code: key.code, modifiers: modifiers)) }
        let failure = ActionOutcome.failed(tr("tasto non inviato: \(chord.key)", "key not sent: \(chord.key)"))
        guard await post(.down) else { return failure }

        // The key is down: every way out below releases it.
        let length = Double(min(ms, GestureLimits.maxKeyHoldMs))
        let began = environment.uptime()
        var due = 0.0
        var abort: ActionOutcome?
        while abort == nil, due < length {
            // By the clock: a check that took long does not make it last longer.
            due = min(max(due + HeldKey.repeatMs, (environment.uptime() - began) * 1000), length)
            if !(await environment.sleep(until: began + due / 1000)) || Task.isCancelled {
                abort = .failed(tr("tasto rilasciato prima del tempo", "key released early"))
            } else if let refusal = secureEventInputBlock() {
                abort = refusal
            } else if inputGate(snapshot) != nil {
                // Not `.staleTarget`, after which the caller would hold it again.
                abort = .failed(tr("tasto rilasciato prima del tempo: davanti c'è un'altra app", "key released early: another app is in front"))
            } else if due >= HeldKey.firstRepeatMs, due < length, !(await post(.again)) {
                abort = failure
            }
        }
        for _ in 0..<PointerGestures.releaseAttempts where await post(.up) { return abort ?? .ok }
        return Self.keyNotReleased
    }
}
