// OnlySkyKit — starting before the sentence is over, with partials on (`Session+QuickReaction`).
//
// 0. A first step that can do no harm (`InstantGrammar.leadingStep`: a new tab, scrolling, the search in the page) is done like the opening of
//    an app below, on the same conditions; the two keys only with a browser in front, and none while OnlySky's own menu is in use.
// 1. The head start. «Apri Firefox e cerca…», «guarda subito su Slack se…»: the app is known long before the end, so it is brought to
//    the front while the owner is still speaking (`InstantGrammar.leadingOpen`; for a web search or a site, the browser). One thing
//    happens here, once per sentence. The whole sentence still becomes the turn, which counts it as its first step
//    (`TurnRun.takeHeadStart`). It takes: act mode, nothing running, the same app in two partials in a row with more words after its
//    name (or the name last at the first silence, unless opening it is all that is asked), and a sentence that Core's filter is certain about, or a likely one right after OnlySky spoke or did something, with no people
//    talking. Never when only the owner may command (whose voice it is, is known at the end), while a voice is learned or the board draws,
//    for an excluded app, with secure keyboard input on, or without the gate's plain yes.
// 2. The early reading. At the first silence after a sentence that may be over (`OpenMicFilter.mayBeOver`), what would be done a moment later is done at once: the
//    screen is made ready and, for an order that is certain or likely, the planner's first request goes out with it (`PreparedScreen`); for
//    a doubtful sentence the addressee judge is asked. It counts only if the final has the same words, whatever its marks and capitals; more words make it void. So the
//    models are sent only what they would be sent anyway, unless the sentence goes on after all or was not for OnlySky. Not asked early:
//    with people talking (but for a certain order), when only the owner may command, or more than twice in a sentence; the judge also not
//    when the owner's voice alone may settle it, or over half of its calls a minute; the planner never for a sentence that is `.unsure`.
//
// As for every partial, nothing of this is journaled, logged or stored, but the opened app and what the models cost.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkySpeech

/// An app opened, or another first step taken, while the sentence that needs it was still being said.
final class HeadStart: Sendable, Equatable {
    let action: Action
    let startedAt: Date
    private let opening: Task<Opened?, Never>

    struct Opened: Sendable {
        let outcome: ActionOutcome
        /// The bundle ID in front before it; nil: not known.
        let before: String?
    }

    var app: String? { if case .open(let app) = action { app } else { nil } }

    init(_ action: Action, startedAt: Date, open: @escaping @Sendable () async -> Opened?) {
        self.action = action
        self.startedAt = startedAt
        opening = Task { await open() }
    }

    /// Once the Mac answered; nil: it was not asked after all.
    func opened() async -> Opened? { await opening.value }

    static func == (one: HeadStart, other: HeadStart) -> Bool { one === other }
}

/// The step a sentence begins with, to be taken before it is over. `endsThere`: it is the last thing said so far.
struct LeadingStep: Equatable, Sendable {
    let action: Action
    let endsThere: Bool
}

/// What was made ready and asked at the first silence after `text`.
final class EarlyReading: Sendable {
    let text: String
    let peopleTalking: Bool
    private let screen: Task<PreparedScreen?, Never>
    private let judgement: Task<Consultation?, Never>?

    init(
        text: String, peopleTalking: Bool, screen: Task<PreparedScreen?, Never>, judgement: Task<Consultation?, Never>?
    ) {
        self.text = text
        self.peopleTalking = peopleTalking
        self.screen = screen
        self.judgement = judgement
    }

    deinit { screen.cancel() }

    /// The screen for a final with the same words.
    func prepared(for final: String) async -> PreparedScreen? {
        saysTheSame(final) ? await screen.value : nil
    }

    /// The final may be written by another engine: a full stop more, a capital less.
    private func saysTheSame(_ final: String) -> Bool {
        final == text || TextNormalizer.normalize(final) == TextNormalizer.normalize(text)
    }

    /// The verdict on a final with the same words, if what the judge was told still holds. Somebody else's voice, known by now, is
    /// for the judge to hear.
    func consultation(for final: String, peopleTalking: Bool, speaker: SpeakerFact?) async -> Consultation? {
        guard saysTheSame(final), peopleTalking == self.peopleTalking, speaker != .someoneElse else { return nil }
        return await judgement?.value
    }
}

/// What the addressee judge said of a doubtful sentence.
struct Consultation: Sendable {
    /// `.unknown` also at the monthly cap, when it is not asked.
    var verdict = AddresseeVerdict.unknown
    var spentUSD = 0.0
    /// How long the judge took; nil when it was not asked.
    var judgeMs: Int?
}

extension Session {
    /// At most this many early questions to the judge, and to the planner, in one sentence.
    static let maxEarlyJudgements = 2

    // MARK: - The head start

    /// Words still being said are surely enough for OnlySky to open the app they need.
    func opensAhead(_ judged: OpenMicVerdict, context: OpenMicContext, now: Date) -> Bool {
        switch judged {
        case .command: true
        case .likelyCommand: (context.inConversation || afterActing(context, now: now) != nil) && !peopleTalking(now: now)
        case .ignore, .unsure: false
        }
    }

    /// The first step of `text`, still being said, that may be taken now, whomever it is for.
    func leadingStep(in text: String, context: OpenMicContext) -> LeadingStep? {
        if let open = leadingApp(in: text, context: context) { return LeadingStep(action: .open(app: open.app), endsThere: open.endsThere) }
        guard mode == .act, !context.turnRunning, !AlertPhrases.mayBeForLater(text), let action = deps.router.grammar.leadingStep(Self.bareWords(text)) else { return nil }
        return LeadingStep(action: action, endsThere: false)
    }

    /// The app that `text`, still being said, needs in front, whomever it is for.
    func leadingApp(in text: String, context: OpenMicContext) -> LeadingOpen? {
        guard mode == .act, !context.turnRunning, !AlertPhrases.mayBeForLater(text) else { return nil }
        let grammar = deps.router.grammar
        let bare = Self.bareWords(text)
        // An app open with a site's own name comes before the browser.
        let named = grammar.webSearch(bare) != nil ? nil : grammar.leadingOpen(bare, openApps: deps.openApps?().map(\.name) ?? [])
        let lead = named ?? (grammar.webSearch(bare) != nil || grammar.leadsToTheWeb(bare)
            ? LeadingOpen(app: deps.defaultBrowser?() ?? "Safari", endsThere: false) : nil)
        guard let lead, !leavesAppToModel(bare, preferences), !OpenedApp.namesExcludedApp(lead.app, excluded: deps.gate.policy.offLimitsBundleIDs)
        else { return nil }
        return lead
    }

    /// The sentence paused after the app's name, and asks for more than opening it (that alone is over at once, and its turn opens it).
    func pausesAfterApp(_ lead: LeadingStep?, in text: String, covers: Bool) -> Bool {
        lead?.endsThere == true && covers && deps.router.grammar.match(Self.bareWords(text)) == nil
    }

    /// Under the session's lock: `lead` was seen in this partial of `tracked`; the second time in a row it is done, if it `opens`, and at once
    /// if the sentence `pauses` there.
    func noteLeadingStep(
        _ lead: LeadingStep?, opens: Bool, pauses: Bool, tracked: inout PartialSegment, now: Date, generation: Int, in state: inout Shared
    ) {
        defer { tracked.leadingStep = lead?.action }
        guard opens, let lead, pauses || (!lead.endsThere && lead.action == tracked.leadingStep), tracked.headStart == nil, mayActAhead(state) else { return }
        let action = lead.action
        tracked.headStart = HeadStart(action, startedAt: now) { [weak self] in await self?.stepAhead(action, generation: generation) }
    }

    /// Nothing runs, and anybody may command: whose voice this is, is not known yet.
    private func mayActAhead(_ state: Shared) -> Bool {
        !Self.turnRunning(state) && !state.onlyOwner && state.enrolment == nil && state.board?.isDrawing != true && state.dictation == nil
    }

    private func stepAhead(_ action: Action, generation: Int) async -> HeadStart.Opened? {
        let front = await deps.frontWindow?.frontWindow()
        if case .open = action {} else {
            guard let front, !front.bundleID.isEmpty, deps.ownMenuIsInUse?() != true else { return nil }
            if case .key = action, !deps.gate.isBrowser(front.bundleID) { return nil }
        }
        let verdict = await deps.gate.evaluate(
            action, target: nil, context: GateContext(utterance: "", appName: "", bundleID: front?.bundleID ?? "")
        )
        guard verdict == .allow, !deps.secureInput.isEnabled, isListening(generation), shared.withLock({ mayActAhead($0) }) else { return nil }
        let outcome = await deps.actor.perform(action, snapshot: nil)
        if outcome == .ok {
            emit(.aside(Messages.doneAhead(action), done: true))
            // What is read next must show it.
            if case .open = action {} else { _ = await deps.settler.waitForSettle(timeoutMs: timing.settleTimeoutMs) }
        }
        return HeadStart.Opened(outcome: outcome, before: front?.bundleID)
    }

    // MARK: - The early reading

    /// Whether `text`, followed by a first silence, is worth an early reading, and what it is made of.
    struct EarlyPlan {
        let text: String
        /// The filter is not certain: the judge will be asked.
        let asks: Bool
        /// It is likely an order (`OpenMicVerdict.likelyCommand`).
        var isLikely = false
        /// The likely answer is yes: the screen is made ready.
        let prepares: Bool
        /// The planner may be asked ahead.
        let asksPlanner: AsksPlanner
        let inConversation: Bool
        /// It takes up what the last turn left open (`plannerTakesUp`): the planner's, whatever a label or the grammar would match.
        var takesUp = false

        enum AsksPlanner { case never, unlessPeopleTalk, always }
    }

    func earlyPlan(for text: String, judged: OpenMicVerdict, context: OpenMicContext, now: Date) -> EarlyPlan? {
        let filter = OpenMicFilter()
        let takesUp = plannerTakesUp(text, now: now) && (judged == .command || replyAnswer(text, verdict: judged, now: now) == .request)
        guard !context.turnRunning, filter.mayBeOver(text, answers: takesUp), !filter.isStopListening(text),
              !deps.router.grammar.isStop(Self.bareWords(text), whileRunning: false), speakerMode(text) == nil,
              // The words that follow «inizia a dettare» go to no model.
              !isAboutItself(text), DictationPhrases.opening(text) == nil else { return nil }
        if takesUp {
            return EarlyPlan(text: text, asks: false, prepares: true, asksPlanner: .always, inConversation: context.inConversation, takesUp: true)
        }
        // The owner's voice may make it a command, but it is known only later and may come out unsure: the judge is asked all the same.
        let ownerSettlesIt = deps.speakerIdentifier?.isVoiceLearned == true
            && (ownerMatters(text, context: context) || afterActing(context, now: now).map { ownerMatters(text, context: $0) } == true)
        // What is asked of the selected text is not the planner's, unless there is none (`TurnRun+SelectedText`).
        let isOfSelection = SelectedTextPhrases.order(in: text) != nil
        switch judged {
        case .command:
            return EarlyPlan(text: text, asks: false, prepares: true, asksPlanner: isOfSelection ? .never : .always, inConversation: context.inConversation)
        case .likelyCommand:
            return EarlyPlan(
                text: text, asks: true, isLikely: true, prepares: true, asksPlanner: isOfSelection ? .never : .unlessPeopleTalk, inConversation: context.inConversation
            )
        case .unsure:
            return EarlyPlan(
                text: text, asks: true, prepares: ownerSettlesIt, asksPlanner: .never, inConversation: context.inConversation
            )
        case .ignore: return nil
        }
    }

    /// Under the session's lock, once per text.
    func readEarly(_ plan: EarlyPlan, tracked: inout PartialSegment, now: Date, generation: Int, in state: inout Shared) {
        guard tracked.early?.text != plan.text, mayActAhead(state), offerAnswer(plan.text, state, now: now) == nil else { return }
        let peopleTalking = peopleTalking(state, now: now)
        let asks = plan.asks && !peopleTalking && deps.addresseeJudge != nil && tracked.earlyJudgements < Self.maxEarlyJudgements
        guard asks || plan.prepares else { return }
        if asks { tracked.earlyJudgements += 1 }
        let asksPlanner = switch plan.asksPlanner {
        case .always: tracked.earlyRequests < Self.maxEarlyJudgements
        case .unlessPeopleTalk: !peopleTalking && tracked.earlyRequests < Self.maxEarlyJudgements
        case .never: false
        }
        if asksPlanner { tracked.earlyRequests += 1 }
        let (segment, head) = (tracked.id, tracked.headStart)
        let look = Task { [weak self] () -> LocalPath? in
            _ = await head?.opened()
            guard let self, self.isListening(generation) else { return nil }
            // The app opened ahead is only now coming in front.
            return await self.localPath(plan.text, inConversation: plan.inConversation, looksAgain: head != nil, matches: !plan.takesUp)
        }
        let screen = Task { [weak self] () -> PreparedScreen? in
            guard plan.prepares, case .none(let seen?)? = await look.value, !Task.isCancelled else { return nil }
            let opened = await head?.opened()?.outcome == .ok ? head?.action : nil
            return self?.prepareScreen(for: plan.text, look: seen, asksPlanner: asksPlanner, opened: opened)
        }
        let judgement = !asks ? nil : Task { [weak self] () -> Consultation? in
            // While an app opens the judge is asked at once: should the screen turn out to take the sentence, its verdict is not looked at.
            if head == nil { guard case .none? = await look.value else { return nil } }
            guard let self, let judge = self.deps.addresseeJudge else { return nil }
            let now = self.timing.now()
            let limit = self.timing.addresseeJudgeCallsPerMinute / 2
            let share = plan.isLikely ? nil : self.timing.doubtfulJudgeCallsPerMinute
            let taken = self.shared.withLock { state -> Bool in
                guard state.openMic.generation == generation, state.openMic.status == .on else { return false }
                // Speech went on while the screen was read.
                if let open = state.openMic.partial, open.id == segment, open.text != plan.text { return false }
                return state.openMic.takeJudgeCall(now: now, limit: limit, doubtfulLimit: share)
            }
            guard taken else { return nil }
            return await self.consult(judge, about: plan.text, peopleTalking: peopleTalking, speaker: nil, askedAt: now)
        }
        tracked.early = EarlyReading(text: plan.text, peopleTalking: peopleTalking, screen: screen, judgement: judgement)
    }

    /// Asks the addressee judge about `text`, and counts what it cost. At the monthly cap no model is asked.
    func consult(
        _ judge: any AddresseeJudging, about text: String, peopleTalking: Bool, speaker: SpeakerFact?, askedAt now: Date
    ) async -> Consultation {
        var result = Consultation()
        guard monthlyRefusal() == nil else { return result }
        let meter = deps.costMeter
        let before = meter.totalUSD
        result.verdict = await judge.judge(
            transcript: text, recentTurns: memoryContext(now: now), peopleTalking: peopleTalking, speaker: speaker
        ).verdict
        result.judgeMs = Int((timing.now().timeIntervalSince(now) * 1_000).rounded())
        result.spentUSD = max(0, meter.totalUSD - before)
        // The judge's spend reaches the monthly total now, whether the sentence runs or not (a turn it
        // admits also counts it as its own spend).
        if let warning = recordMonthlySpend() { announce(warning) }
        return result
    }
}

extension TurnRun {
    /// What was opened while the sentence was still being said is the turn's first step. A failed try is only written down: the turn
    /// goes on as if there had been none.
    func takeHeadStart() async {
        guard let head = listening?.headStart, let opened = await head.opened() else { return }
        let action = head.action
        recorder.append(action, outcome: opened.outcome)
        guard opened.outcome == .ok else { return }
        recentActions.append("\(ActionParser.render(action)) → \(Self.describe(opened.outcome))")
        noteProgress(action, target: nil)
        performedSteps.append((action, nil))
        doneAhead = action
        guard let app = head.app else { return }
        hasOpenedApp = true
        openedAhead = (app, opened.before)
    }

    /// The rest of `actions`, without the step already taken; opening an app twice does nothing.
    func withoutDoneAhead(_ actions: [Action]) -> [Action] {
        guard let doneAhead, actions.first == doneAhead, !Self.isOpen(doneAhead) else { return actions }
        return Array(actions.dropFirst())
    }

    /// The table for routing, once the app opened ahead is in front; false: read it as always. An app still starting is waited for as before
    /// a key meant for it.
    func readAppOpenedAhead() async -> Bool {
        guard let (app, before) = openedAhead else { return false }
        openedAhead = nil
        opensForMore = true
        defer { opensForMore = false }
        // Not known what was in front: only the app's own name says that it is there.
        _ = await waitForOpenedApp(app, leaving: before)
        return snapshotIsLive
    }
}
