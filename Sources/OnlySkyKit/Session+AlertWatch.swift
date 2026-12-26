// OnlySkyKit — watching for what the alerts wait for (`Session+Alerts`). One task for all of them, only while there are any.
//
// - A round reads each app once, where its windows are: nothing comes to the front and the pointer does not move. Only the apps that an alert
//   names are read, and none behind a locked screen or while a password is being typed. A round that finds nothing new makes the next one wait
//   longer (`alertPollMs` to `alertPollMaxMs`), and one that took long takes at most a tenth of the time.
// - The next time alert is never waited past; a Mac that slept tells of it as it wakes. In between nothing is looked at.
// - What only an eye can tell is asked of a model on a screenshot, in a task of its own so that nothing waits for it: when no task runs, on the
//   terms of every look at the screen (`frontToWatch`), only if the picture has changed, further and further apart, and `alertMaxLooks` times at most.
//   One that names an app is looked at only with that app in front, and holds up none of the others. None while the owner dictates, nor afterwards
//   while what they dictated may still be in a window (`Session+DictatedInSight`): no model sees that because of an alert.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform

/// What a round has read, each thing once; nil or missing: it could not be, or nobody needs it.
struct AlertRound: Equatable {
    var windows: [String: [AppWindowText]] = [:]
    var apps: [OpenApp]?
    var files: [String]?

    /// What `check` makes of it. `names`: every name an app goes by.
    func sight(for check: AlertCheck, names: (OpenApp) -> [String]) -> AlertSight {
        switch check {
        case .textAppears(let text, let app):
            return windows[app.bundleID].map { Self.sight(of: text, in: $0) } ?? .none
        case .textDisappears(let text, let app):
            // It has gone with the app.
            if let apps, !apps.contains(where: { $0.bundleID == app.bundleID }) { return .text([]) }
            return windows[app.bundleID].map { Self.sight(of: text, in: $0) } ?? .none
        case .appOpens(let app), .appQuits(let app):
            guard let apps else { return .none }
            // One that was not open when it was named is known by name alone.
            return .running(apps.contains { open in
                app.bundleID.isEmpty ? names(open).contains { OpenedApp.matches(app.name, name: $0) } : open.bundleID == app.bundleID
            })
        case .downloadFinishes: return files.map(AlertSight.files) ?? .none
        case .time, .sound, .screen: return .none
        }
    }

    private static func sight(of text: String, in windows: [AppWindowText]) -> AlertSight {
        .text(windows.map { .init(window: $0.window, page: $0.page, matches: AlertWatch.lines(with: text, in: $0.text), isComplete: $0.isComplete) })
    }
}

private extension AlertCheck {
    /// Only looking again and again tells: the hour comes by itself, a sound is heard by the listener.
    var isLookedFor: Bool {
        switch self {
        case .time, .sound: false
        case .textAppears, .textDisappears, .appOpens, .appQuits, .downloadFinishes, .screen: true
        }
    }
}

/// How long the watch waits, and what it has read.
private struct AlertPace {
    private var last: AlertRound?
    private(set) var waitMs = 0
    private(set) var nextRound = ContinuousClock.now
    /// The names of the apps, which are on the disk.
    var names: [String: [String]] = [:]

    mutating func read(_ round: AlertRound, took: Duration, timing: SessionTiming) {
        waitMs = round == last ? min(waitMs * 2, timing.alertPollMaxMs) : timing.alertPollMs
        last = round
        nextRound = .now + max(.milliseconds(waitMs), took * 10)
    }
}

extension Session {
    // MARK: - The task

    /// Under the lock: a new one, for the alerts there are now, in the place of the one before.
    func watchAlerts(_ state: inout Shared) {
        state.alerts.watch?.cancel()
        guard !state.alerts.isEmpty, !state.stopped else {
            state.alerts.watch = nil
            return
        }
        let nap = Nap()
        state.alerts.nap = nap
        state.alerts.watch = Task { [weak self, timing] in
            var pace = AlertPace()
            while let pause = await self?.lookForAlerts(&pace) { await nap.rest(pause, timing.rest) }
        }
    }

    /// Nil: nothing is waited for any more, or another task has taken over.
    private func lookForAlerts(_ pace: inout AlertPace) async -> Duration? {
        carryOutDue()
        showUnread()
        var sights: [Int: AlertSight] = [:]
        if ContinuousClock.now >= pace.nextRound {
            let standing = shared.withLock { $0.alerts.standing }
            let start = ContinuousClock.now
            let round = await readRound(for: standing.map(\.check))
            pace.read(round, took: .now - start, timing: timing)
            for alert in standing { sights[alert.id] = round.sight(for: alert.check) { names(of: $0, &pace.names) } }
        }
        let now = timing.now()
        let outcome = shared.withLock { state -> (told: [StandingAlert], over: [StandingAlert])? in
            guard !Task.isCancelled, !state.stopped else { return nil }
            let told = takeFired(&state, now: now) { alert in
                if case .time = alert.check { return alert.watch.look(.none, at: now) }
                return sights[alert.id].map { alert.watch.look($0, at: now) } ?? false
            }
            for index in state.alerts.standing.indices where state.alerts.standing[index].awaitsDownload && state.alerts.standing[index].watch.isDownloading {
                state.alerts.standing[index].awaitsDownload = false
                state.alerts.standing[index].expiresAt = now.addingTimeInterval(Double(timing.alertMaxAgeMs) / 1_000)
            }
            let over = state.alerts.standing.filter { now >= $0.expiresAt }
            state.alerts.standing.removeAll { now >= $0.expiresAt }
            return (told, over)
        }
        guard let outcome else { return nil }
        tell(of: outcome.told)
        for alert in outcome.over { write(Messages.alertOver(alert.words)) }
        tellOfSoundOff()
        lookAtScreenIfDue(now: now)
        carryOutDue()
        let (isDark, isLocked) = (screenIsDark, deps.screenIsLocked?() == true)
        return shared.withLock { state in
            guard !Task.isCancelled else { return nil }
            guard !state.alerts.isEmpty else {
                state.alerts.watch = nil
                return nil
            }
            var pause = Duration.milliseconds(timing.alertRestMs)
            if state.alerts.standing.contains(where: \.check.isLookedFor) { pause = min(pause, max(pace.nextRound - .now, .milliseconds(1))) }
            // What waits for the screen is woken when it comes back (`screenMayHaveChanged`).
            if state.alerts.shown != nil, !isDark { pause = min(pause, .milliseconds(timing.alertLineMs)) }
            if !state.alerts.due.isEmpty, !isLocked { pause = min(pause, .milliseconds(timing.alertDuePollMs)) }
            for alert in state.alerts.standing {
                var date = alert.expiresAt
                if case .time(let hour) = alert.check { date = min(date, hour) }
                pause = min(pause, .seconds(max(0.001, date.timeIntervalSince(now))))
            }
            return pause
        }
    }

    // MARK: - A round

    /// What the Mac answers at once: the apps that are open, the names in the Downloads folder.
    func roundOfMac(for checks: [AlertCheck]) -> AlertRound {
        var round = AlertRound()
        if checks.contains(where: { if case .downloadFinishes = $0 { true } else { false } }) { round.files = deps.downloads?() }
        if checks.contains(where: { $0.app != nil }) { round.apps = deps.openApps?() }
        return round
    }

    func readRound(for checks: [AlertCheck]) async -> AlertRound {
        var round = roundOfMac(for: checks)
        var toRead: [String] = []
        for check in checks {
            switch check {
            case .textAppears(_, let app), .textDisappears(_, let app): if !toRead.contains(app.bundleID) { toRead.append(app.bundleID) }
            case .downloadFinishes, .appOpens, .appQuits, .time, .sound, .screen: break
            }
        }
        for bundleID in toRead where !CaptureGuard.isExcluded(bundleID, by: neverLookedAt) {
            guard mayReadWindows, !Task.isCancelled, let windows = await deps.appWindows?.read(bundleID), mayReadWindows else { continue }
            round.windows[bundleID] = windows
        }
        return round
    }

    private var mayReadWindows: Bool { !deps.secureInput.isEnabled && deps.screenIsLocked?() != true }

    func names(of app: OpenApp, _ known: inout [String: [String]]) -> [String] {
        if let names = known[app.bundleID] { return names }
        let names = [app.name] + (deps.appNames?(app.bundleID) ?? [])
        known[app.bundleID] = names
        return names
    }

    // MARK: - With a model's eye

    /// A screen can be looked at now, and a model asked about it.
    var canJudgeScreen: Bool { deps.screenJudge != nil && deps.frontWindow != nil && monthlyRefusal() == nil }

    private func lookAtScreenIfDue(now: Date) {
        shared.withLock { state in
            guard state.alerts.looking == nil, state.dictation == nil, !Self.turnRunning(state), !Task.isCancelled, state.alerts.standing.contains(where: { $0.isDueForLook(at: now) }) else { return }
            state.alerts.looking = Task { [weak self] in
                await self?.lookAtScreen(now: now)
                self?.shared.withLock { $0.alerts.looking = nil }
            }
        }
    }

    /// One look, for the one that has been due the longest among those that the app in front can answer; when there cannot be one they stay due.
    private func lookAtScreen(now due: Date) async {
        guard let judge = deps.screenJudge, let locator = deps.frontWindow, canJudgeScreen, deps.screenIsLocked?() != true, let front = await frontToWatch(locator) else { return }
        let waiting = shared.withLock { $0.alerts.standing }.filter { $0.isDueForLook(at: due) && $0.check.app.map { $0.bundleID == front.bundleID } ?? true }
        guard let alert = waiting.min(by: { $0.nextLook < $1.nextLook }), case .screen(let condition, _) = alert.check else { return }
        guard !(await mayShowDictated()) else { return waitForDictated(waiting) }
        guard let frame = try? await deps.capturer.captureFrame(maxLongEdge: PlannerEscalation.captureLongEdge),
              deps.screenIsLocked?() != true, await frontToWatch(locator)?.bundleID == front.bundleID else { return }
        // Again: it may have come into sight, or have been dictated, while the picture was being taken.
        guard !(await mayShowDictated()) else { return waitForDictated(waiting) }
        let now = timing.now()
        let isNew = shared.withLock { state in
            guard !Task.isCancelled, state.dictation == nil, !Self.turnRunning(state), let index = state.alerts.standing.firstIndex(where: { $0.id == alert.id }) else { return false }
            state.alerts.standing[index].nextLook = now.addingTimeInterval(max(Double(timing.alertLookMinMs) / 1_000, now.timeIntervalSince(alert.watch.setAt) / 8))
            defer { state.alerts.standing[index].lastFrame = frame.jpeg }
            return state.alerts.standing[index].lastFrame != frame.jpeg
        }
        guard isNew else { return }
        let spent = deps.costMeter.totalUSD
        let answer = await judge.isTrue(condition, on: frame.jpeg)
        let cost = max(0, deps.costMeter.totalUSD - spent)
        if let warning = recordMonthlySpend() { emit(.spoke(warning)) }
        settleLook(of: alert.id, answer: answer, costUSD: cost)
    }

    /// Not at every round: the windows of an app take a while to read. Said once for each alert, which may wait for long.
    private func waitForDictated(_ waiting: [StandingAlert]) {
        let next = timing.now().addingTimeInterval(Double(timing.alertLookMinMs) / 1_000)
        let isNews = shared.withLock { state in
            guard !Task.isCancelled, state.dictation == nil, let last = waiting.map(\.id).max() else { return false }
            for index in state.alerts.standing.indices where waiting.contains(where: { $0.id == state.alerts.standing[index].id }) { state.alerts.standing[index].nextLook = next }
            defer { state.alertHeldByDictation = max(state.alertHeldByDictation, last) }
            return last > state.alertHeldByDictation
        }
        if isNews { write(Messages.alertWaitsForDictated) }
    }

    private func settleLook(of id: Int, answer: Bool?, costUSD: Double) {
        let now = timing.now()
        let (told, over, isAlreadySo) = shared.withLock { state -> ([StandingAlert], StandingAlert?, Bool) in
            guard !Task.isCancelled, let index = state.alerts.standing.firstIndex(where: { $0.id == id }) else { return ([], nil, false) }
            state.alerts.standing[index].looks += 1
            state.alerts.standing[index].spentUSD += costUSD
            // With no answer the same picture is still to be read, and what comes next is the first.
            if answer == nil { state.alerts.standing[index].lastFrame = nil } else { state.alerts.standing[index].answers += 1 }
            let told = takeFired(&state, now: now) { $0.id == id && $0.watch.look(answer.map(AlertSight.answer) ?? .none, at: now) }
            guard let index = state.alerts.standing.firstIndex(where: { $0.id == id }) else { return (told, nil, false) }
            let alert = state.alerts.standing[index]
            // So from the first look: nobody could say so when it was set. For one that goes off every time it is no news.
            let isAlreadySo = answer != nil && alert.answers == 1 && alert.watch.isAlreadySo && alert.timesLeft == nil
            guard isAlreadySo || alert.looks >= timing.alertMaxLooks else { return (told, nil, false) }
            state.alerts.standing.remove(at: index)
            return (told, alert, isAlreadySo)
        }
        tell(of: told)
        guard let over else { return }
        write(isAlreadySo ? Messages.alertAlreadySo(over.check, acts: over.acts) : over.hasHappened ? Messages.alertUsedUp(over.words) : Messages.alertOver(over.words))
    }
}
