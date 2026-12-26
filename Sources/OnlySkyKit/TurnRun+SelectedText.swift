// OnlySkyKit — what is asked of the text the owner has selected («traduci questo in inglese», «accorcialo», «tutto maiuscolo», «leggimelo»), or of all
// the text of the field they are in when nothing is selected and it is short.
//
// The selection is read through Accessibility, in the app in front only (`FocusedFieldReading`): never an excluded app nor a password, and nothing
// at all while secure keyboard input is on. What the Mac can do by itself (a word for another, capitals, counting) needs no model; the rest is one small
// text-only request (`TextEditing`). A new text is typed over the selected one, under the gate's own rule (`SafetyGate.decideReplacement`), and «annulla»
// gives the old one back (`ReplacedText`).
//
// Nothing of the owner's may be lost: where typing would lose some of it (`SafetyGate.obstacle`), where nobody said which part of a document is meant
// (`SafetyGate.isPlainField`), where nothing can be typed, or when the selection is no longer the same, the new text is shown instead. After ⌘A nothing
// is left selected, whatever ends the turn: the next letter typed would erase it all.
//
// No selection that can be read, and it is a request like any other, for the planner. The texts are the owner's: neither journaled nor remembered.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform

/// The text being worked on, and what takes its place.
struct TextReplacement {
    let original: String
    let text: String
    /// Asked once more right before the first letter: judging it takes time, and so may the owner's hands.
    var isStillSelected: (() async -> Bool)?
}

extension TurnRun {
    static let selectionRouteName = "selection"
    /// With nothing selected, a field with more than this is a document: which part of it is meant, nobody said.
    static let shortField = 2_000

    /// False: nothing to work on, and nothing was done.
    func worksOnSelection() async -> Bool {
        guard admission == .request, !followsInstruction, let order = SelectedTextPhrases.order(in: utterance), let reader = deps.ui as? any FocusedFieldReading,
              mode == .act || !order.changesText, order.task == nil || deps.textEditor != nil else { return false }
        await loadSnapshot()
        guard !isCancelled else { return true }
        guard snapshotIsLive, !isExcludedApp(snapshot) else { return false }
        guard !refusesForSecureInput() else { return true }
        let field: FocusedField
        switch await reader.focusedField(of: snapshot.bundleID, maxCharacters: TextEditor.maxTextLength) {
        case .unknown: return false
        case .selectionTooLong:
            noteSelectionRoute()
            fail(Messages.selectionTooLong)
            return true
        case .field(let read): field = read
        }
        // Again: from here to where the text goes, to a model or aloud, nothing is waited for.
        guard !refusesForSecureInput() else { return true }
        guard !field.isSecure, let selection = field.selection else { return false }
        let isWhole = selection.allSatisfy(\.isWhitespace)
        let element = TargetResolver.focusedElement(in: snapshot)
        // With nothing selected, what may be typed again as a whole.
        let isPlain = isWhole && deps.gate.isPlainField(element, holding: field.text ?? "", andElements: field.holdsElements, context: gateContext(for: .type(element: nil, text: ""), target: element))
        if isWhole {
            switch order {
            case .letterCase where !SelectedTextPhrases.namesText(in: utterance): return false
            case .replace where !isPlain: return false
            default: break
            }
        }
        guard let original = isWhole ? shortText(of: field) : selection else { return false }

        var done: String?
        switch order {
        case .replace(let old, let new):
            // Not there: it may be about something else on the screen.
            guard let text = SelectedTextWork.replacing(old, with: new, in: original) else { return false }
            done = text
        case .letterCase(let letters): done = SelectedTextWork.letters(letters, original)
        default: break
        }
        noteSelectionRoute()
        switch order {
        case .count(let unit):
            answer(Messages.counted(unit, SelectedTextWork.count(unit, in: original)))
        case .readAloud where deps.soundIsOff?() == true:
            answer(Messages.readingWithNoSound, voiced: false)
        case .readAloud:
            answer(Messages.readingAloud, voiced: false)
            session.readAloud(original)
        case .summarize:
            if let summary = await written(.summary, of: original) { answer(Messages.scrub(summary, maxLength: Messages.maxTalkLength)) }
        default:
            let isInstant = done != nil
            if done == nil, let task = order.task { done = await written(task, of: original) }
            guard let done, !isCancelled else { break }
            let replacement = TextReplacement(original: original, text: SelectedTextWork.fitted(done, to: original))
            startReplyLine()
            if replacement.text == SelectedTextWork.fitted(original, to: original) {
                answer(Messages.nothingToChange)
            } else if field.isEditable, let why = reasonToShow(replacement, isInstant: isInstant, needsSelection: isWhole && !isPlain) {
                show(replacement.text, because: why)
            } else {
                await put(replacement, in: field, isWhole: isWhole, isInstant: isInstant, reader)
            }
        }
        return true
    }

    /// A password may be on the screen, or being typed: nothing is read, and what was goes nowhere.
    private func refusesForSecureInput() -> Bool {
        guard deps.secureInput.isEnabled else { return false }
        noteSelectionRoute()
        _ = stopForSecureInput()
        return true
    }

    private func shortText(of field: FocusedField) -> String? {
        let element = TargetResolver.focusedElement(in: snapshot)
        guard field.isEditable, let text = field.text, text.count <= Self.shortField, !text.allSatisfy(\.isWhitespace),
              !SafetyGate.isSearchField(element), element.map(SearchFocus.isAddressField) != true else { return nil }
        return text
    }

    private func noteSelectionRoute() {
        recorder.record.route = Self.selectionRouteName
        recorder.mark(.routed)
        noteSpeechToRoute()
        recorder.hidesText = true
        remembersTurn = false
    }

    func answer(_ text: String, voiced: Bool = true) {
        shownReply = text
        speak(text, voiced: voiced)
    }

    /// The model's text, shown as it comes. Nil: it failed (and that was said), or the turn was stopped.
    private func written(_ task: TextTask, of original: String) async -> String? {
        guard let editor = deps.textEditor else { return nil }
        if let refusal = session.monthlyRefusal() {
            fail(refusal)
            return nil
        }
        startReplyLine()
        var text = ""
        do {
            for try await piece in editor.edit(original, task) {
                guard !isCancelled else { return nil }
                markOnce(.firstToken)
                noteFirstWords()
                text += piece
                replyLine = Messages.scrub(text, maxLength: Messages.maxTalkLength)
                session.emit(.replyPartial(replyLine))
            }
        } catch {
            guard !isCancelled else { return nil }
            startReplyLine()
            fail((error as? TextEditError)?.message ?? session.talkFailure(error))
            return nil
        }
        return isCancelled ? nil : text
    }

    // MARK: - In its place

    private func show(_ text: String, because why: String) {
        answer(text.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespacesAndNewlines))
        session.emit(.voiceNotice(why))
    }

    /// Why the new text is only shown; nil: it may be typed.
    private func reasonToShow(_ replacement: TextReplacement, isInstant: Bool, needsSelection: Bool) -> String? {
        let element = TargetResolver.focusedElement(in: snapshot)
        let isInCell = element.map { element in snapshot.elements.contains { $0.role == "AXCell" && ($0.id == element.id || $0.frame.contains(element.frame)) } } ?? false
        switch deps.gate.obstacle(to: replacement.text, over: replacement.original, in: gateContext(for: .type(element: nil, text: ""), target: element), isInCell: isInCell) {
        case .object: return Messages.textHoldsObject
        case .layout: return Messages.textHasLayout
        case nil: break
        }
        if !isInstant, SelectedTextWork.losesSome(replacement.text, of: replacement.original) { return Messages.newTextLosesSome }
        return needsSelection ? Messages.selectToWrite : nil
    }

    private func put(_ replacement: TextReplacement, in field: FocusedField, isWhole: Bool, isInstant: Bool, _ reader: any FocusedFieldReading) async {
        let element = TargetResolver.focusedElement(in: snapshot)
        let lineBreak = deps.gate.lineBreak(in: element, context: gateContext(for: .type(element: nil, text: ""), target: element))
        let lines = replacement.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        // Elsewhere a Return in its text would send it.
        let byLines = lines.count > 1 && lineBreak != KeyChord(modifiers: [], key: "return")
        guard field.isEditable else { return answer(replacement.text) }
        guard replacement.text.contains(where: { !$0.isWhitespace }) else { return fail(TextEditError.noText.message) }
        guard !byLines || lineBreak != nil else { return show(replacement.text, because: Messages.textHasLayout) }
        // Judged all together, without the line breaks that are not typed.
        var judged = byLines ? TextReplacement(original: replacement.original, text: lines.joined(separator: " ")) : replacement
        if byLines, await deps.gate.decideReplacement(
            of: judged.original, with: judged.text, target: element, context: gateContext(for: .type(element: nil, text: ""), target: element)
        )?.verdict != .allow { return show(replacement.text, because: Messages.notTypedHere) }

        /// The same text is still there to be typed over.
        func isStill(selected: Bool) async -> Bool {
            guard let now = await readField(reader), now.identity == field.identity else { return false }
            return selected ? now.selection == replacement.original : now.text == replacement.original
        }
        // ⌘A goes nowhere else; and a model takes its time.
        if isWhole || !isInstant, !(await isStill(selected: !isWhole)) {
            guard !isCancelled else { return }
            return show(replacement.text, because: Messages.selectionChanged)
        }
        let last = session.shared.withLock { $0.replaced }
        if isWhole {
            let selected = await runSteps([.key(Self.selectAll)])
            // It changes nothing: the rewrite before is still there to be taken back.
            session.shared.withLock { $0.replaced = last }
            var isSelected = false
            for attempt in 0..<Self.fieldChecks where selected && !isSelected && !isCancelled {
                if attempt > 0 { await timing.sleep(Self.fieldPollMs) }
                isSelected = await isStill(selected: true)
            }
            guard isSelected, !isCancelled else {
                let isLeft = await leavesSelected(field, reader)
                if selected, !isCancelled {
                    show(replacement.text, because: isLeft ? Messages.leftSelected : Messages.selectionFailed)
                } else if isLeft {
                    session.emit(.voiceNotice(Messages.leftSelected))
                }
                return
            }
        }
        judged.isStillSelected = { await isStill(selected: true) }
        replacing = judged
        defer { replacing = nil }
        // Before the first letter: from then on, whatever stops it, «annulla» knows what was there.
        let replaced = ReplacedText(replacement, in: field, place: FieldPlace(snapshot, field: element), isWhole: isWhole, after: last)
        session.shared.withLock { $0.replaced = replaced }
        let start = byLines ? lines[0] : replacement.text
        var (isSent, isTyped) = (true, false)
        switch await act(start.isEmpty ? .key(KeyChord(modifiers: [], key: "delete")) : .type(element: nil, text: start)) {
        case .proceed: isTyped = byLines ? await typeLines(lines.dropFirst(), with: lineBreak!, in: field, reader) : true
        case .stale:
            isSent = false
            if !isCancelled { show(replacement.text, because: Messages.selectionChanged) }
        case .ownerSpoke: (isSent, leftForInstruction) = (false, true)
        case .endTurn, .stop: break
        }
        let hasBegun = isSent ? await noteWhatIsThere(replaced, isTyped: isTyped, reader) : false
        let end = isTyped ? TypedEnd(replacement.text, in: snapshot, field: element) : nil
        session.shared.withLock { state in
            state.typedEnd = end
            // What was sent and is not seen may still come: «annulla» looks for it first.
            if !hasBegun, !isSent || !replaced.isKnown { state.replaced = last }
        }
        if isWhole, !hasBegun, await leavesSelected(field, reader) { session.emit(.voiceNotice(Messages.leftSelected)) }
    }

    /// Read once more: what «annulla» will find, and whether it is what was typed. False: nothing of the new text is there.
    private func noteWhatIsThere(_ replaced: ReplacedText, isTyped: Bool, _ reader: any FocusedFieldReading) async -> Bool {
        func isUnchanged(_ field: FocusedField?) -> Bool { field?.selection == replaced.original || field?.text.map(replaced.isBack) == true }
        // Not in the turn's own task: a stopped one waits for nothing.
        let (now, isStill) = await Task { () -> (FocusedField?, Bool) in
            var (now, same) = (await readField(reader), 1)
            // The last letters may still be on their way, and in a slow app the first; what changes no more is as the app wants it.
            for _ in 1..<2 * Self.fieldChecks {
                let isSeen = isTyped ? now?.text.map(replaced.isAsTyped) != false : !isUnchanged(now)
                guard !isSeen, same < Self.fieldChecks || isUnchanged(now) else { break }
                await timing.sleep(Self.fieldPollMs)
                let next = await readField(reader)
                same = next?.text == now?.text ? same + 1 : 1
                now = next
            }
            return (now, same >= Self.fieldChecks)
        }.value
        guard !isUnchanged(now) else { return isTyped }
        let isAsTyped = now?.text.map(replaced.isAsTyped) == true
        // Stopped after the last letter, it is all there.
        if !isTyped, !replaced.isKnown || !isAsTyped { session.emit(.voiceNotice(Messages.typedInPart)) }
        guard replaced.isKnown, let text = now?.text else { return true }
        var replaced = replaced
        replaced.note(text, isAll: isAsTyped || isTyped && isStill)
        session.shared.withLock { $0.replaced = replaced }
        if isTyped, isStill, !isAsTyped { session.emit(.voiceNotice(Messages.changedByApp)) }
        return true
    }

    /// Nothing stays selected of what ⌘A selected here, also when the turn was stopped: → goes only to the same field, of the same app. True: it could
    /// not go there.
    private func leavesSelected(_ field: FocusedField, _ reader: any FocusedFieldReading) async -> Bool {
        guard allSelectedIn != nil else { return false }
        allSelectedIn = nil
        // Not in the turn's own task: a stopped one waits for nothing.
        return await Task {
            var isPressed = false
            for attempt in 0..<Self.fieldChecks {
                // ⌘A may still be on its way.
                if attempt > 0 { await timing.sleep(Self.fieldPollMs) }
                guard let now = await readField(reader), now.identity == field.identity else { return true }
                if now.selection.map({ $0.allSatisfy(\.isWhitespace) }) ?? isPressed {
                    if isPressed { return false }
                } else {
                    guard await deps.actor.perform(.key(KeyChord(modifiers: [], key: "right")), snapshot: snapshot) == .ok else { return true }
                    isPressed = true
                }
            }
            return isPressed
        }.value
    }

    /// Judged already (`put`); the key that breaks a line sends nothing.
    private func typeLines(_ lines: ArraySlice<String>, with lineBreak: KeyChord, in field: FocusedField, _ reader: any FocusedFieldReading) async -> Bool {
        for line in lines {
            // The owner may have clicked elsewhere meanwhile.
            if let now = await readField(reader), now.identity != field.identity {
                fail(Messages.staleNoReplan)
                return false
            }
            for action in [Action.key(lineBreak)] + (line.isEmpty ? [] : [.type(element: nil, text: line)]) {
                guard !isCancelled else { return false }
                switch await deps.actor.perform(action, snapshot: snapshot) {
                case .ok: continue
                case .staleTarget: fail(Messages.staleNoReplan)
                case .failed(let why): fail(Messages.actionFailed(why))
                }
                return false
            }
        }
        return true
    }

    private static let selectAll = KeyChord(modifiers: [.cmd], key: "a")
}

private extension SelectedTextOrder {
    /// What a model is asked for; nil: the Mac does it.
    var task: TextTask? {
        switch self {
        case .translate(let language): .translation(into: language)
        case .shorten: .shorter
        case .formal: .moreFormal
        case .informal: .lessFormal
        case .simplify: .simpler
        case .correct: .corrected
        case .summarize: .summary
        case .readAloud, .count, .replace, .letterCase: nil
        }
    }

    var changesText: Bool {
        switch self {
        case .summarize, .readAloud, .count: false
        default: true
        }
    }
}
