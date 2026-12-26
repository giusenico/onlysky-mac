// OnlySkyKit — a turn's side of the standing alerts (`Session+Alerts`): the planner's `set_alert`, and the turn that one starts.
//
// Only the owner's own sentences leave an alert behind (`AlertPhrases`), never what the screen says or the model makes of it: the call is refused
// in a turn whose words do not ask for one. What is kept is those words. A turn that an alert started goes by the same ones: it may leave a line to be
// told, but nothing more to be done, unless the owner asks for it anew. What the owner asked to be told is told, though the model asks to do it.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels

extension TurnRun {
    static let setAlertLine = "set_alert"

    func setAlert(_ alert: PlannerAlert) async -> PlannerAlertAnswer {
        let (kind, answer) = await answer(to: alert)
        recorder.record.actions.append(Self.setAlertLine)
        // The kind alone: neither the model's words nor the screen's.
        switch answer {
        case .set(_, let isAlreadySo): recorder.record.outcomes.append("ok: \(kind ?? "")\(isAlreadySo ? ", already so" : "")")
        case .refused(let refusal): recorder.record.outcomes.append(refusal.journalLine)
        }
        return answer
    }

    private func answer(to alert: PlannerAlert) async -> (kind: String?, PlannerAlertAnswer) {
        guard !ended, !isCancelled, deps.keepsAlerts, !(alert.acts && control.onlyLooks) else { return (nil, .refused(.unavailable)) }
        guard let request = alertRequest() else { return (nil, .refused(.notAsked)) }
        if alert.acts, request.isOld { return (nil, .refused(.nested)) }
        switch check(for: alert.watch, askedAt: request.askedAt, isForTomorrow: AlertPhrases.isForTomorrow(request.words)) {
        case .failure(let refusal): return (nil, .refused(refusal.reason))
        case .success(let check):
            let acts = alert.acts && AlertPhrases.asksToAct(request.words)
            let answer = await session.setAlert(check, acts ? .act : .tell, words: request.words, for: control)
            if case .set(let line, _) = answer {
                noteFirstWords()
                if let shown = session.tellBeside(line) { told.append(shown) }
            }
            return ("\(check.kind), \(acts ? "act" : "tell")", answer)
        }
    }

    /// The owner's words that ask for an alert, with what they said after them. `isOld`: they are the ones another alert has already followed.
    private func alertRequest() -> (words: String, askedAt: Date, isOld: Bool)? {
        let before: [(text: String, isOld: Bool)]
        var own = ownersWords.withLock { $0.later }
        if let fired = control.firedAlert {
            before = [(fired.words, true)]
        } else {
            before = session.wordsBefore(utterance, now: timing.now())
            if !TurnMemory.isContinuation(utterance) { own.insert(utterance, at: 0) }
        }
        let sentences = before + own.map { ($0, false) }
        guard let index = sentences.lastIndex(where: { AlertPhrases.asks($0.text) }) else { return nil }
        let words = sentences[index...].map { sentence in
            let text = sentence.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return index == sentences.count - 1 || text.last.map { ".!?…".contains($0) } == true ? text : text + "."
        }
        // «Fra dieci minuti» counts from when it was said.
        let isTheRequest = control.firedAlert == nil && index == before.count
        return (TurnMemory.clip(words.joined(separator: " "), TurnMemory.maxTaskLength), isTheRequest ? startedAt : timing.now(), sentences[index].isOld)
    }

    // MARK: - What to look at

    private struct Refused: Error { let reason: PlannerAlertRefusal }

    /// `isForTomorrow`: the owner said so. It counts more than the day the model gives.
    private func check(for watch: PlannerAlert.Watch, askedAt: Date, isForTomorrow: Bool) -> Result<AlertCheck, Refused> {
        func inApp(_ name: String, mustBeOpen: Bool = true, _ check: (AlertApp) -> AlertCheck) -> Result<AlertCheck, Refused> {
            if OpenedApp.namesExcludedApp(name, excluded: excludedBundleIDs) { return .failure(Refused(reason: .offLimitsApp)) }
            guard let app = session.openApp(named: name) else {
                return mustBeOpen ? .failure(Refused(reason: .unknownApp(name))) : .success(check(AlertApp(name: name, bundleID: "")))
            }
            return CaptureGuard.isExcluded(app.bundleID, by: excludedBundleIDs) ? .failure(Refused(reason: .offLimitsApp)) : .success(check(app))
        }
        switch watch {
        case .textAppears(let text, let app): return inApp(app) { .textAppears(text, app: $0) }
        case .textDisappears(let text, let app): return inApp(app) { .textDisappears(text, app: $0) }
        case .appOpens(let app): return inApp(app, mustBeOpen: false) { .appOpens($0) }
        case .appQuits(let app): return inApp(app) { .appQuits($0) }
        case .downloadFinishes(let name): return .success(.downloadFinishes(named: name))
        case .after(let seconds):
            let date = askedAt.addingTimeInterval(seconds)
            return isForTomorrow && Calendar.current.isDate(date, inSameDayAs: timing.now()) ? .failure(Refused(reason: .notToday)) : .success(.time(date))
        case .at(let hour, let minute, let isTomorrow):
            let clock = SpokenClock(hour: hour, minute: minute, isTomorrow: isTomorrow || isForTomorrow)
            guard let date = clock.date(after: timing.now(), calendar: .current) else {
                return .failure(Refused(reason: .unavailable))
            }
            return .success(.time(date))
        case .sound(let name): return AwaitedSound(rawValue: name).map { .success(.sound($0)) } ?? .failure(Refused(reason: .unavailable))
        case .screen(let condition, let app):
            guard let app else { return .success(.screen(condition, app: nil)) }
            return inApp(app) { .screen(condition, app: $0) }
        }
    }

    // MARK: - It has happened

    /// The turn that an alert starts. An order that the Mac carries out by itself needs no model; for the rest the planner gets the owner's
    /// sentence, and is told that what it waits for has happened (`Messages.alertNote`).
    func carryOut(_ alert: StandingAlert) async {
        recorder.record.actions.append(Session.firedAction(alert))
        recorder.record.outcomes.append("ok")
        await loadSnapshot()
        guard !isCancelled else { return }
        let isExcluded = snapshotIsLive && isExcludedApp(snapshot)
        if let actions = session.stepsLater(utterance, preferences: preferences), !isExcluded || actions.allSatisfy(Self.isOpen) {
            mayLeaveRest = mode == .act && canGoOnWithPlanner
            record(.instant(actions))
            alertOrder = AlertOrder(alert: alert, reach: AlertReach(of: actions))
            await runInstant(actions)
            alertOrder = nil
            if leavesRest || takesCorrection() { await goOnWithPlanner() }
            return
        }
        guard !isExcluded else {
            if panelStillOver == nil { forgetTurns() }
            fail(excludedAppMessage)
            return
        }
        record(.planner)
        await runPlannerRoute()
    }
}

extension Session {
    /// The open app that `name` means: the one called so, or the first that may be.
    func openApp(named name: String) -> AlertApp? {
        let apps = (deps.openApps?() ?? []).filter { !$0.bundleID.isEmpty }
        var known: [String: [String]] = [:]
        let wanted = OpenedApp.normalize(name)
        let app = apps.first { names(of: $0, &known).contains { OpenedApp.normalize($0) == wanted } }
            ?? apps.first { names(of: $0, &known).contains { OpenedApp.matches(name, name: $0) } }
        return app.map { AlertApp(name: $0.name, bundleID: $0.bundleID) }
    }

    /// What the owner had said of the task that a turn with `utterance` goes on with, and whether an alert had started it.
    func wordsBefore(_ utterance: String, now: Date) -> [(text: String, isOld: Bool)] {
        shared.withLock { $0.memory }.goingOn(utterance, now: now).flatMap { note in
            ([note.utterance] + note.instructions).filter { !TurnMemory.isContinuation($0) }.map { ($0, note.isFromAlert) }
        }
    }

    /// Leaves an alert behind the turn of `control`, after a first look at what it waits for: what is so already is no news.
    func setAlert(_ check: AlertCheck, _ purpose: AlertPurpose, words: String, for control: TurnControl) async -> PlannerAlertAnswer {
        if case .downloadFinishes = check { await askForDownloads(for: control) }
        let now = timing.now()
        var watch = AlertWatch(check, setAt: now)
        if let refusal = await firstLook(&watch) { return .refused(refusal) }
        var place: AlertPlace?
        if needsPlace(words, purpose) {
            place = await placeNow()
            if place == nil { return .refused(.unavailable) }
        }
        let warning = soundNote(for: check, purpose)
        return shared.withLock { state in
            guard !state.stopped, !control.isCancelled else { return .refused(.unavailable) }
            guard let line = stand(watch, purpose, words: words, at: place, now: now, in: &state) else { return .refused(.tooMany(AlertsState.max)) }
            return .set(line: line + warning, isAlreadySo: watch.isAlreadySo)
        }
    }

    /// Under the lock: from now on it is waited for. What to tell the owner; nil: there are as many as there may be.
    func stand(_ watch: AlertWatch, _ purpose: AlertPurpose, words: String, at place: AlertPlace? = nil, now: Date, in state: inout Shared) -> String? {
        // Said by the owner, never by the model; an hour comes once.
        var repeats = AlertPhrases.repeats(words)
        if case .time = watch.check { repeats = false }
        var expiresAt = repeats ? .distantFuture : now.addingTimeInterval(Double(timing.alertMaxAgeMs) / 1_000)
        if case .time = watch.check { expiresAt = .distantFuture }
        // The one they mean may be over, or yet to begin.
        let awaitsDownload = if case .downloadFinishes = watch.check { !repeats && !watch.isDownloading } else { false }
        if awaitsDownload { expiresAt = now.addingTimeInterval(Double(timing.alertNoDownloadMs) / 1_000) }
        // The same again takes the place of the one before, unless that one is to do or say something else.
        let same = state.alerts.standing.firstIndex { $0.check == watch.check && $0.purpose == purpose && (purpose != .act || $0.words == words) }
        guard same != nil || state.alerts.standing.count < AlertsState.max else { return nil }
        if let same { state.alerts.standing.remove(at: same) }
        state.alerts.lastID += 1
        let timesLeft = repeats ? AlertsState.maxTimes : nil
        state.alerts.standing.append(StandingAlert(
            id: state.alerts.lastID, purpose: purpose, words: words, expiresAt: expiresAt, watch: watch, place: place, awaitsDownload: awaitsDownload, timesLeft: timesLeft, nextLook: now
        ))
        if watch.check.rings(for: purpose) { state.alerts.sound = .unseen }
        alertsChanged(&state)
        var line = Messages.alertSet(watch.check, purpose: purpose, timesLeft: timesLeft, now: now)
        if awaitsDownload { line += " " + Messages.alertNoDownload }
        // Tomorrow's is lost with OnlySky.
        if case .time(let date) = watch.check, now.distance(to: date) > 3_600, !Calendar.current.isDate(date, inSameDayAs: now) { line += " " + Messages.alertNeedsOpen }
        return line
    }

    /// Why it cannot be watched for; nil when it can.
    private func firstLook(_ watch: inout AlertWatch) async -> PlannerAlertRefusal? {
        switch watch.check {
        case .time: return nil
        case .sound: return hearsSounds ? nil : .notListening
        // Its own first look comes when the turn is over.
        case .screen: return canJudgeScreen ? nil : .noLooks
        case .textAppears, .textDisappears, .appOpens, .appQuits, .downloadFinishes: break
        }
        let round = await readRound(for: [watch.check])
        var known: [String: [String]] = [:]
        let sight = round.sight(for: watch.check) { names(of: $0, &known) }
        switch (watch.check, sight) {
        case (.downloadFinishes, .none): return .downloadsClosed
        case (_, .none): return watch.check.app.map { .unreadable($0.name) } ?? .unavailable
        case (.textAppears(_, let app), .text), (.textDisappears(_, let app), .text):
            // Titles and nothing under them: the app does not say what it shows.
            let windows = round.windows[app.bundleID] ?? []
            if !windows.isEmpty, windows.allSatisfy({ !$0.text.contains("\n") }) { return .unreadable(app.name) }
        default: break
        }
        _ = watch.look(sight, at: watch.setAt)
        if case .textDisappears = watch.check, watch.isAlreadySo { return .notThere }
        return nil
    }
}

private extension PlannerAlertRefusal {
    var journalLine: String {
        switch self {
        case .notAsked: "not asked"
        case .tooMany: "too many"
        case .nested: "nested"
        case .unknownApp: "unknown app"
        case .offLimitsApp: "app off limits"
        case .unreadable: "unreadable app"
        case .notThere: "not there"
        case .downloadsClosed: "downloads closed"
        case .notListening: "not listening"
        case .notToday: "not today"
        case .noLooks: "no looks"
        case .unavailable: "not available"
        }
    }
}
