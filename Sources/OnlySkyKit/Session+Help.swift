// OnlySkyKit — «cosa posso dire?» (`HelpPhrases`): the list of what can be said (`HelpTable`), at once, with no model and no turn. The app shows it
// and turns its pages (`SessionEvent.help`); here is what it opens on, what is in front, and what takes it away.
//
// It goes with any other command, which runs all the same, with Esc or a stop word, and with the owner's own click outside it (the app knows
// where). Where nothing can show it (the command line) «cosa puoi fare?» is a question like any other.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform

/// For the list on the screen.
public enum HelpStep: Equatable, Sendable {
    case open(HelpScene)
    /// The next page.
    case turn
    case close
    /// The owner's own click, scroll or key, wherever it was.
    case ownerActs
}

extension Session {
    /// What `text` asks of the list.
    func helpCommand(_ text: String) -> HelpCommand? {
        deps.helpIsUp.flatMap { HelpPhrases.command(text, isUp: $0()) }
    }

    /// But for «aiuto!», and for people who are talking to each other. While the board draws all of it is the diagram's.
    func isSurelyForHelp(_ text: String) -> Bool {
        helpCommand(text) != nil && !HelpPhrases.isCry(text) && !shared.withLock { $0.board?.isDrawing == true }
    }

    /// False: it is about something else. Never a turn, as `movesBar`.
    func changesHelp(_ text: String) -> Bool {
        switch helpCommand(text) {
        case .open: showHelp()
        case .turn: emit(.help(.turn))
        case .close: closeHelp()
        case nil: return false
        }
        return true
    }

    /// The list, on what is in front now. An app that is slow to say what its window holds is not waited for.
    public func showHelp() {
        let ask = shared.withLock { state in
            state.helpAsked += 1
            return state.helpAsked
        }
        Task {
            guard let front = await deps.frontWindow?.frontWindow() else { return openHelp(ask, HelpScene()) }
            let app: HelpScene.App = deps.gate.isBrowser(front.bundleID) ? .browser : front.bundleID == "com.apple.finder" ? .finder : .other
            guard !deps.secureInput.isEnabled, !CaptureGuard.isExcluded(front.bundleID, by: neverLookedAt.union([CaptureGuard.ownBundleID])) else {
                return openHelp(ask, HelpScene(app: app))
            }
            let limit = Task {
                guard (try? await Task.sleep(for: .milliseconds(timing.helpReadMaxMs))) != nil else { return }
                openHelp(ask, HelpScene(app: app, hasControls: true))
            }
            async let hasSelection = somethingIsSelected(in: front.bundleID)
            var table = await readyLook()?.table
            if table == nil { table = try? await deps.ui.snapshot(maxElements: timing.maxElements) }
            let field = table.flatMap(TargetResolver.focusedElement(in:))
            let isSelected = await hasSelection
            limit.cancel()
            openHelp(ask, HelpScene(
                app: app, isWriting: field.map { NumberedControl.isField($0) && !$0.secure } ?? false, hasSelection: isSelected,
                hasControls: table?.elements.contains { NumberedControl.kind(of: $0) != nil } ?? false
            ))
        }
    }

    /// Whether, never what: with one character asked for, more than that is only said to be too long.
    private func somethingIsSelected(in bundleID: String) async -> Bool {
        await (deps.ui as? any FocusedFieldReading)?.focusedField(of: bundleID, maxCharacters: 1) == .selectionTooLong
    }

    /// Once for each `ask`, and not after something took it back.
    private func openHelp(_ ask: Int, _ scene: HelpScene) {
        shared.withLock { state in
            guard state.helpAsked == ask, !state.stopped else { return }
            state.helpAsked += 1
            emit(.help(.open(scene)))
        }
    }

    /// Up, or about to be: no more.
    func closeHelp() {
        shared.withLock { $0.helpAsked += 1 }
        if deps.helpIsUp?() == true { emit(.help(.close)) }
    }
}
