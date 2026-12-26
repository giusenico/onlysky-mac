// OnlySkyKit — what is said of the alerts with no turn and no model (`Session+OwnWords`): the ones there are («che avvisi ho?», «annulla l'avviso»,
// «quanto manca?»), and the ones whose words leave no doubt («timer di dieci minuti», «quando finisce il download avvisami»). What the Mac cannot
// watch for by itself, or is not sure of, is no words of its own: the planner reads it, as ever.
import Foundation
import OnlySkyContract
import OnlySkyCore

enum AlertWords {
    case command(AlertCommand)
    case timer(TimerCommand)
    case plain(AlertCheck, AlertPurpose)
    /// «Rimanda di cinque minuti»: the ones that have just rung.
    case snooze(seconds: Int)
    /// «Ferma il timer», when it has already rung and none other stands.
    case hasRung
}

extension StandingAlert {
    /// By what it waits for and by what the owner had said: they may call it by either.
    func knownAs(now: Date) -> String { Messages.alertSet(check, purpose: acts ? .tell : purpose, timesLeft: nil, now: now) + " " + words }

    /// It is one of those: a timer, a wake-up call, a reminder.
    func isMeant(by command: TimerCommand) -> Bool {
        let kind: TimerCommand.Kind = switch command {
        case .howLong: .timer
        case .remove(let kind, _), .removeAll(let kind): kind
        }
        return switch (purpose, kind) {
        case (.timer, .timer), (.wake, .wake), (.reminder, .reminder): true
        default: false
        }
    }
}

extension Session {
    /// Nil: `text` is about something else, or it is the planner's. To remove one, or to ask how long is left, there must be one.
    func alertWords(_ text: String) -> AlertWords? {
        guard deps.keepsAlerts else { return nil }
        if let command = AlertPhrases.command(text), command == .list || !alerts.isEmpty { return .command(command) }
        if let command = TimerCommand(text) {
            if !standing(for: command).isEmpty { return .timer(command) }
            if command != .howLong, !haveJustRung.isEmpty { return .hasRung }
        }
        if let putOff = RingPhrases.snooze(text), !haveJustRung.isEmpty, !putOff.isVague || laterIsAboutRing { return .snooze(seconds: putOff.seconds) }
        return PlainAlert(text).flatMap { alert in check(for: alert).map { .plain($0, alert.purpose) } }
    }

    /// `partial`, still being said, may be going to remove one.
    func mayOpenAlertCommand(_ partial: String) -> Bool {
        let standing = shared.withLock { $0.alerts.standing + ($0.alerts.ringing?.alerts ?? []) }
        return !standing.isEmpty && TimerCommand.mayOpen(partial, hasTimer: standing.contains { if case .timer = $0.purpose { true } else { false } })
    }

    /// Nobody says it to somebody else in the room, as they may «svegliami alle sette» or «chiudi la porta fra cinque minuti»: an order for later
    /// needs OnlySky's name, a conversation with it or the judge's word, like one for now.
    func isSurelyOfAlerts(_ text: String) -> Bool {
        switch alertWords(text) {
        case .command, .timer, .hasRung, .plain(_, .timer): true
        case .snooze, .plain, nil: false
        }
    }

    func changesAlerts(_ text: String) -> Bool {
        switch alertWords(text) {
        case nil: return false
        case .command(let command): carryOut(command)
        case .timer(let command): carryOut(command)
        case .plain(let check, let purpose): setsAlert(check, purpose, words: text)
        case .snooze(let seconds): snooze(seconds, words: text)
        case .hasRung: tell(Messages.alertHasRung)
        }
        return true
    }

    // MARK: - The ones there are

    private func carryOut(_ command: AlertCommand) {
        let standing = shared.withLock { $0.alerts.standing }
        switch command {
        case .list: tell(standing.isEmpty ? Messages.noAlerts : Messages.alertList(standing.map { $0.line(now: timing.now()) }))
        case .removeAll: tell(Messages.alertsRemoved(dropAlerts()))
        case .remove(let about): remove(about, among: standing)
        }
    }

    private func carryOut(_ command: TimerCommand) {
        let standing = standing(for: command)
        switch command {
        case .howLong: tell(Messages.timeLeft(standing.map { ($0.purpose, $0.date?.timeIntervalSince(timing.now()) ?? 0) }))
        case .remove(_, let about): remove(about, among: standing)
        case .removeAll:
            standing.forEach { removeAlert($0.id) }
            tell(standing.map { Messages.alertRemoved($0.purpose, line: $0.line(now: timing.now())) }.joined(separator: " "))
        }
    }

    /// The one that `about` means.
    private func remove(_ about: String?, among standing: [StandingAlert]) {
        let now = timing.now()
        let lines = standing.map { $0.line(now: now) }
        let meant = about.map { AlertPhrases.lines(about: $0, in: standing.map { $0.knownAs(now: now) }) } ?? Array(standing.indices)
        guard meant.count == 1 else { return tell(Messages.whichAlert(lines)) }
        removeAlert(standing[meant[0]].id)
        tell(Messages.alertRemoved(standing[meant[0]].purpose, line: lines[meant[0]]))
    }

    func standing(for command: TimerCommand) -> [StandingAlert] {
        shared.withLock { $0.alerts.standing }.filter { $0.isMeant(by: command) }
    }

    // MARK: - A new one

    /// What the Mac has to look at. Nil: it cannot tell by itself.
    private func check(for alert: PlainAlert) -> AlertCheck? {
        // «Guida» shows and does nothing: the planner says so.
        if alert.purpose == .act, mode != .act { return nil }
        let now = timing.now()
        switch alert.wait {
        case .after(let seconds): return .time(now.addingTimeInterval(Double(seconds)))
        case .at(let clock): return clock.next(after: now, wakes: alert.purpose == .wake, calendar: .current).map(AlertCheck.time)
        case .downloadFinishes: return deps.downloads?() != nil || mayAskForDownloads ? .downloadFinishes(named: nil) : nil
        case .sound(let sound): return .sound(sound)
        case .appQuits(let name): return watched(openApp(called: name)).map(AlertCheck.appQuits)
        case .appOpens(let name): return watched(openApp(called: name) ?? deps.installedApp?(name)).map(AlertCheck.appOpens)
        }
    }

    private func watched(_ app: OpenApp?) -> AlertApp? {
        app.flatMap { $0.bundleID.isEmpty || CaptureGuard.isExcluded($0.bundleID, by: neverLookedAt) ? nil : AlertApp(name: $0.name, bundleID: $0.bundleID) }
    }

    private func openApp(called name: String) -> OpenApp? {
        var known: [String: [String]] = [:]
        let wanted = OpenedApp.normalize(name)
        return deps.openApps?().first { !$0.bundleID.isEmpty && names(of: $0, &known).contains { OpenedApp.normalize($0) == wanted } }
    }

    private func setsAlert(_ check: AlertCheck, _ purpose: AlertPurpose, words: String) {
        let now = timing.now()
        if case .downloadFinishes = check, mayAskForDownloads { return setAfterAskingForDownloads(words) }
        if case .sound = check, !hearsSounds { return tell(Messages.soundAlertNeedsListening) }
        guard needsPlace(words, purpose) else { return stands(check, purpose, words: words, at: nil, setAt: now) }
        let removals = shared.withLock { $0.alerts.removals }
        Task { [weak self] in
            guard let self else { return }
            let place = await placeNow()
            // Everything was taken back meanwhile.
            guard shared.withLock({ !$0.stopped && $0.alerts.removals == removals }) else { return }
            if let place { stands(check, purpose, words: words, at: place, setAt: now) } else { tell(Messages.alertNeedsPlace) }
        }
    }

    private func stands(_ check: AlertCheck, _ purpose: AlertPurpose, words: String, at place: AlertPlace?, setAt now: Date) {
        var watch = AlertWatch(check, setAt: now)
        _ = watch.look(roundOfMac(for: [check]).sight(for: check) { [$0.name] }, at: now)
        guard var line = shared.withLock({ stand(watch, purpose, words: TurnMemory.clip(words, TurnMemory.maxTaskLength), at: place, now: now, in: &$0) }) else {
            return tell(Messages.tooManyAlerts(AlertsState.max))
        }
        if watch.isAlreadySo { line += " " + Messages.alertNextTime }
        line += soundNote(for: check, purpose)
        note(words, action: TurnRun.setAlertLine, outcome: "ok: \(check.kind), \(purpose == .act ? "act" : "tell")", reply: line)
        tell(line)
    }
}
