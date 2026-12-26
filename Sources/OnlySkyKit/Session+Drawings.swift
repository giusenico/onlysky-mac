// OnlySkyKit — what OnlySky draws over the apps (`draw_on_screen`): marks at their places and one card. The session keeps what is up and
// says so whole (`SessionEvent.drawings`); the app only shows it. A picture: no app changes, nothing is judged by it, no action waits
// for it.
//
// When it goes. The marks belong to what they were put on, so they go with the first thing that may have moved it: the owner's click,
// scroll or key, OnlySky's own next action, another window in front or the same one moved, `drawnMarksMaxMs`. The card is something to
// keep in view: it stays through all of that, and goes when another app comes in front with no task running (a task's card follows it
// from app to app), or `drawnCardMaxMs` after its last change. Esc, «togli i segni» (`DrawingPhrases`), the planner's `clear` and the
// end of the session take everything.
//
// Not noticed: a page that changes by itself, with no input and in the same window.
//
// The planner's `point_at` mark of an act turn that only answered («dov'è …») stays up under the marks' rules (`keepMark`).
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels

struct DrawingsState {
    var scene = ScreenDrawing()
    /// The planner's mark (`guidancePoint`) outlived its turn.
    var hasLooseMark = false
    /// The window in front that what is up was drawn over; nil: not known.
    var front: FrontWindow?
    var marksSince = Date.distantPast
    var cardSince = Date.distantPast
    /// Looks at the window in front and at the clock while something is up.
    var watch: Task<Void, Never>?

    var isUp: Bool { hasLooseMark || !scene.isEmpty }
}

extension Session {
    /// The planner's `draw_on_screen` in the turn of `control`. Answers with everything that is up afterwards.
    func draw(_ change: ScreenDrawingChange, for control: TurnControl) async -> ScreenDrawingAnswer {
        let front = await windowDrawnOver()
        let now = timing.now()
        return shared.withLock { state -> ScreenDrawingAnswer in
            // Esc meanwhile took everything away.
            guard !state.stopped, !control.isCancelled else { return .unavailable }
            guard let next = state.drawings.scene.changed(by: change) else { return .tooMany(up: state.drawings.scene.marks.count) }
            if change == .clear { dropLooseMark(&state) }
            if next.marks != state.drawings.scene.marks { state.drawings.marksSince = now }
            state.drawings.cardSince = now
            state.drawings.front = front
            show(next, &state)
            watchDrawings(&state)
            return .shown(next)
        }
    }

    /// The mark of a turn that is over stays: it is the answer.
    func keepMark() {
        let now = timing.now()
        shared.withLock { state in
            state.drawings.hasLooseMark = true
            state.drawings.marksSince = now
            // Known at the first look (`checkDrawings`).
            if state.drawings.scene.isEmpty { state.drawings.front = nil }
            watchDrawings(&state)
        }
    }

    /// A turn shows a mark of its own, in the place of the one that stayed.
    func markTaken() {
        shared.withLock { $0.drawings.hasLooseMark = false }
    }

    /// What the marks were put on may have moved. The card stays.
    func clearMarks() {
        shared.withLock { clearMarks(&$0) }
    }

    /// Everything goes. False: nothing was up.
    @discardableResult
    func clearDrawings() -> Bool {
        shared.withLock { state in
            guard state.drawings.isUp else { return false }
            dropLooseMark(&state)
            show(ScreenDrawing(), &state)
            return true
        }
    }

    /// Something is drawn, which only the planner can change.
    var hasDrawings: Bool { shared.withLock { !$0.drawings.scene.isEmpty } }

    // MARK: - «Togli i segni»

    /// It asks to take away what is drawn, and something is. While the board draws only the certain words count: the others are for the
    /// diagram.
    func asksToClearDrawings(_ text: String) -> Bool {
        guard DrawingPhrases.clears(text) else { return false }
        return shared.withLock { $0.drawings.isUp && ($0.board?.isDrawing != true || DrawingPhrases.isUnmistakable(text)) }
    }

    /// Typed or said: done at once, by nobody's leave. Never a turn nor an instruction for the running one, as `movesBar`.
    func clearsDrawings(_ text: String) -> Bool {
        asksToClearDrawings(text) && clearDrawings()
    }

    // MARK: - For the planner

    /// The planner's note: what is drawn now (its screenshots do not show it), the day `utterance` speaks of, the recent turns.
    func plannerContext(for utterance: String, now: Date) -> String? {
        let scene = shared.withLock { $0.drawings.scene }
        let parts = [scene.isEmpty ? nil : Messages.drawnNow(scene), memoryContext(for: utterance, now: now)].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    // MARK: - Under the lock

    private func show(_ scene: ScreenDrawing, _ state: inout Shared) {
        guard scene != state.drawings.scene else { return }
        state.drawings.scene = scene
        emit(.drawings(scene))
    }

    private func dropLooseMark(_ state: inout Shared) {
        guard state.drawings.hasLooseMark else { return }
        state.drawings.hasLooseMark = false
        emit(.guidanceCleared)
    }

    private func clearMarks(_ state: inout Shared) {
        dropLooseMark(&state)
        show(ScreenDrawing(card: state.drawings.scene.card), &state)
    }

    // MARK: - The watch

    private func watchDrawings(_ state: inout Shared) {
        guard state.drawings.isUp, state.drawings.watch == nil else { return }
        let pollMs = timing.drawingsPollMs
        state.drawings.watch = Task { [weak self] in
            repeat {
                // In real time, like the watchdog: the session clock decides what is over.
                try? await Task.sleep(for: .milliseconds(pollMs))
            } while await self?.checkDrawings() == true
        }
    }

    /// False: nothing is up any more, and the watch is over.
    private func checkDrawings() async -> Bool {
        let front = await windowDrawnOver()
        let now = timing.now()
        return shared.withLock { state in
            func isOver(_ since: Date, _ maxMs: Int) -> Bool { now.timeIntervalSince(since) * 1_000 >= Double(maxMs) }
            if isOver(state.drawings.marksSince, timing.drawnMarksMaxMs) { clearMarks(&state) }
            if isOver(state.drawings.cardSince, timing.drawnCardMaxMs) { show(ScreenDrawing(marks: state.drawings.scene.marks), &state) }
            if let front {
                if let over = state.drawings.front, over != front {
                    clearMarks(&state)
                    if over.bundleID != front.bundleID, !Self.turnRunning(state) { show(ScreenDrawing(), &state) }
                }
                state.drawings.front = front
            }
            guard state.drawings.isUp, !state.stopped else {
                state.drawings.watch = nil
                return false
            }
            return true
        }
    }

    /// The window in front; nil when it is not known, there is none, or it is OnlySky's own (its menu, its settings): nothing has moved.
    private func windowDrawnOver() async -> FrontWindow? {
        guard let front = await deps.frontWindow?.frontWindow(), front.bundleID != CaptureGuard.ownBundleID else { return nil }
        return front
    }
}

extension TurnRun {
    /// `draw_on_screen`. The journal says how many marks, never the words.
    func draw(_ change: ScreenDrawingChange) async -> ScreenDrawingAnswer {
        guard !ended, !isCancelled else { return .unavailable }
        let answer = await session.draw(change, for: control)
        recorder.record.actions.append(Self.drawLine)
        switch answer {
        case .shown(let scene):
            let marks = scene.marks.count
            recorder.record.outcomes.append(tr("ok: \(marks) segni, \(scene.card == nil ? "nessuna scheda" : "una scheda")",
                "ok: \(marks) \(marks == 1 ? "mark" : "marks"), \(scene.card == nil ? "no card" : "one card")"))
        case .tooMany: recorder.record.outcomes.append(tr("troppi segni", "too many marks"))
        case .unavailable: recorder.record.outcomes.append(tr("non disponibile", "not available"))
        }
        return answer
    }

    static let drawLine = "draw_on_screen"
}

extension Messages {
    /// What is on the screen now, for the planner's note. Model text, flattened when it was drawn; the planner cleans the note again.
    static func drawnNow(_ scene: ScreenDrawing) -> String {
        var text = tr("Disegnato ora da OnlySky sullo schermo (draw_on_screen; gli screenshot non lo mostrano): \(scene.summary).",
            "Drawn on the screen by OnlySky now (draw_on_screen; the screenshots don’t show it): \(scene.summary).")
        if let rows = scene.card?.rows, !rows.isEmpty {
            let lines = rows.map { row in (row.done.map { $0 ? "[x] " : "[ ] " } ?? "") + row.text }
            text += tr(" Righe della scheda: \(lines.joined(separator: "; ")).", " Rows of the card: \(lines.joined(separator: "; ")).")
        }
        return text
    }
}
