// OnlySkyKit — what will ring (`Session+Ring`) on a Mac whose sound is off wakes nobody: the owner reads so in the line that says it is set, and once more, in
// writing, if the sound is turned off later. The volume is theirs: nothing here changes it.
import Foundation
import OnlySkyCore

/// What the Mac's sound has been since the last alert that rings was set, as far as anybody has looked.
enum RingSound {
    /// Not on yet: with it off, the answer has said so.
    case unseen
    case on
    /// Turned off since, and said: once is enough.
    case told
}

extension AlertCheck {
    /// Asked with a time, and only to be told.
    func rings(for purpose: AlertPurpose) -> Bool { if case .time = self { purpose != .act } else { false } }
}

extension Session {
    /// What the answer that sets `check` ends with. Never under the lock: it asks the Mac.
    func soundNote(for check: AlertCheck, _ purpose: AlertPurpose) -> String {
        guard check.rings(for: purpose), let ring = deps.alertRing else { return "" }
        // Whoever has switched them off knows it, and may still read a timer: nobody is woken by reading.
        guard ring.isOn() else { return purpose == .wake ? " " + Messages.alertNeedsOwnSounds : "" }
        return wouldRingUnheard ? " " + Messages.alertNeedsSound : ""
    }

    private var wouldRingUnheard: Bool { deps.alertRing?.isOn() == true && deps.soundIsOff?() == true }

    /// At each look of the watch that every alert has already (`Session+AlertWatch`), once a minute at least: nothing else waits for it.
    func tellOfSoundOff() {
        guard shared.withLock({ $0.alerts.sound != .told && $0.alerts.standing.contains(where: \.rings) }) else { return }
        let isOff = wouldRingUnheard, isSomebodyThere = self.isSomebodyThere, now = timing.now()
        let line = shared.withLock { state -> String? in
            guard isOff else {
                if state.alerts.sound == .unseen { state.alerts.sound = .on }
                return nil
            }
            let next = state.alerts.standing.filter(\.rings).min { ($0.date ?? now) < ($1.date ?? now) }
            guard isSomebodyThere, !state.stopped, state.alerts.sound == .on, let next else { return nil }
            state.alerts.sound = .told
            return next.line(now: now) + " " + Messages.alertNeedsSound
        }
        if let line { write(line) }
    }
}
