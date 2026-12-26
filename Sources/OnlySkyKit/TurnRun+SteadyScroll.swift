// OnlySkyKit — «continua a scorrere»: a turn that scrolls by itself, a little at a time, until it is told to stop (`SteadyScroll`).
//
// It ends as any other turn does: a stop word, double Escape, the owner's hands. It also ends by itself, and without a word: another app in
// front, two minutes, a page that has no more to show, anything else asked of OnlySky (the next turn). Listening goes on: «più piano», «più
// veloce» and «torna su» are for the scroll, not for the pointer (`Session+Pace`), and need no judge.
//
// The first step is an action like any other, judged and journaled. The ones after it are the same scroll in the same app: each stretch
// checks again that the app is in front and that no password field has the keyboard.
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform

/// `SystemActor`; without it a scroll is one step.
protocol SteadyScrolling: Sendable {
    /// Scrolls for `ms`. `.staleTarget`: the app of `snapshot` is not in front any more.
    func scrollSteadily(_ direction: ScrollDirection, pointsPerSecond: Int, forMs ms: Int, snapshot: UISnapshot?) async -> ActionOutcome
}

extension SystemActor: SteadyScrolling {}

extension TurnRun {
    private static let stretchMs = 400
    private static let longestMs = 120_000
    /// The same counted in stretches: it ends even if the clock stands still or a stretch returns at once.
    private static let mostStretches = longestMs / stretchMs
    /// Of so many stretches one is longer and watched, to see whether the page still moves; slow, it moves by a few points in it. Twice
    /// in a row still: the page is over.
    private static let lookEvery = 10, lookMs = 1_000

    /// False: it cannot go on here, one step is all there is.
    func runSteadyScroll(_ scroll: SteadyScroll) async -> Bool {
        guard mode == .act, let actor = deps.actor as? any SteadyScrolling else { return false }
        // The screen is not waited for: it goes on moving.
        switch await act(scroll.step, next: .unknown) {
        case .proceed: dropSettling()
        case .stale: fail(Messages.staleNoReplan)
        case .ownerSpoke: leftForInstruction = true
        case .endTurn, .stop: break
        }
        guard performedSteps.count == 1, snapshotIsLive, !isCancelled else { return true }
        session.steadyScroll(begins: scroll, for: control)
        // Over for good: the page is, or something else is there. Otherwise «continua» takes it up again, but not after a double Esc.
        var isOver = false
        defer {
            let last = session.steadyScroll(for: control)
            session.steadyScrollEnds(for: control)
            if let last, !isOver, !Messages.says(control.cancelReason, Messages.cancelled) { session.noteRepeatable([last.step], in: snapshot.bundleID, scroll: last) }
        }
        let start = timing.now()
        var (stretches, still) = (0, 0)
        while stretches < Self.mostStretches, elapsedMs(since: start) < Self.longestMs, !isCancelled, !session.hasInstruction(for: control), let now = session.steadyScroll(for: control) {
            stretches += 1
            let watcher = stretches.isMultiple(of: Self.lookEvery) && !deps.secureInput.isEnabled ? deps.settler as? any ScreenChangeWaiting : nil
            let ms = watcher == nil ? Self.stretchMs : Self.lookMs
            async let change = watcher?.waitForChange(timeoutMs: ms)
            let outcome = await actor.scrollSteadily(now.direction, pointsPerSecond: now.pointsPerSecond, forMs: ms, snapshot: snapshot)
            guard !isCancelled else { return true }
            isOver = outcome != .ok
            if SecureInputProbe.isRefusal(outcome) { _ = stopForSecureInput() }
            // Another app in front.
            guard !isOver else { return true }
            guard watcher != nil else { continue }
            still = await change == .unchanged ? still + 1 : 0
            isOver = still == 2
            if isOver { return true }
        }
        return true
    }
}

extension Session {
    func steadyScroll(begins scroll: SteadyScroll, for control: TurnControl) {
        shared.withLock { $0.steadyScroll = (control, scroll) }
    }

    func steadyScroll(for control: TurnControl) -> SteadyScroll? {
        shared.withLock { state in state.steadyScroll.flatMap { $0.turn === control ? $0.scroll : nil } }
    }

    func steadyScrollEnds(for control: TurnControl) {
        shared.withLock { state in if state.steadyScroll?.turn === control { state.steadyScroll = nil } }
    }

    var isScrollingSteadily: Bool { shared.withLock { $0.steadyScroll != nil } }

    /// «Più piano», «torna su», said or typed while the page scrolls by itself. False: it is about something else.
    func changesSteadyScroll(_ text: String) -> Bool {
        guard let change = SteadyScroll.change(text) else { return false }
        return shared.withLock { state in
            guard let (turn, scroll) = state.steadyScroll, !turn.isFinished, !turn.isCancelled else { return false }
            state.steadyScroll = (turn, scroll.changed(change))
            return true
        }
    }
}
