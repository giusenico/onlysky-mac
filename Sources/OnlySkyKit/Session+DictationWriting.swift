// OnlySkyKit — what a dictation (`Session+DictationMode`) writes and takes away, in the field it began in.
//
// Before every sentence the field is looked at. Before anything is taken away, what stands before the cursor must end with it: an app may have put a
// word right, and then what it made of it goes (`DictatedText.follow`); a request, or the owner, may have moved the cursor, and then nothing goes and
// it is said. Where the app does not tell its text, only what was typed last goes, with nothing done since.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform

extension Session {
    private static let maxDictatedDrafts = 20

    /// Writes what is waiting, unless it is being done or a turn runs: then after it (`checkDictation`).
    func writeDictated() {
        shared.withLock { state in
            guard let dictation = state.dictation, dictation.writing == nil, dictation.hasWork, !Self.turnRunning(state) else { return }
            let id = dictation.id
            state.dictation?.writing = Task { [weak self] in
                while let self, let next = nextDictated(id) {
                    guard await write(next, id: id) else {
                        shared.withLock { if $0.dictation?.id == id { $0.dictation?.writing = nil } }
                        return
                    }
                }
            }
        }
    }

    /// Nothing is being written any more.
    func dictationIsWritten() async {
        while let writing = shared.withLock({ $0.dictation?.writing }) { await writing.value }
    }

    private struct NextDictated {
        /// Empty: only a look at the field.
        var pieces: [DictatedPiece]
        var text: DictatedText
        var isUnsure: Bool
        var field: DictationField
    }

    private func nextDictated(_ id: Int) -> NextDictated? {
        shared.withLock { state in
            guard var dictation = state.dictation, dictation.id == id else { return nil }
            guard !Task.isCancelled, dictation.hasWork, !Self.turnRunning(state) else {
                state.dictation?.writing = nil
                return nil
            }
            defer { state.dictation = dictation }
            let next = NextDictated(
                pieces: dictation.waiting.isEmpty ? [] : dictation.waiting.removeFirst(), text: dictation.text, isUnsure: dictation.isUnsure, field: dictation.field
            )
            (dictation.isUnsure, dictation.needsLook) = (false, false)
            return next
        }
    }

    /// False: nothing more is written, now or at all.
    private func write(_ next: NextDictated, id: Int) async -> Bool {
        let place: DictationPlace
        switch await lookAtField(next.field) {
        case .there(let found): place = found
        case .behindOwnWindow:
            // OnlySky's own window is in front for a moment: it goes on after it.
            shared.withLock { state in
                guard state.dictation?.id == id else { return }
                if !next.pieces.isEmpty { state.dictation?.waiting.insert(next.pieces, at: 0) }
                state.dictation?.isUnsure = true
            }
            return false
        case .gone(let why):
            if !Task.isCancelled { endDictation(why) }
            return false
        }
        var text = next.text
        if next.isUnsure, !place.isRightAfter(text) {
            text.restart(after: place.before ?? text.text)
            shared.withLock { state in
                guard state.dictation?.id == id else { return }
                let draft = state.nextDictatedDraft()
                state.dictation?.text = text
                state.dictation?.draft = draft
            }
        }
        var pieces = next.pieces
        let ends = pieces.contains(.end)
        pieces.removeAll { $0 == .end }
        if place.lineBreak == nil, pieces.contains(where: { $0 == .newLine || $0 == .newParagraph }) {
            pieces.removeAll { $0 == .newLine || $0 == .newParagraph }
            emit(.voiceNotice(SafetyGate.hasOneLine(place.field) ? Messages.dictationOneLine : Messages.dictationNoLineBreak))
        }
        if !pieces.isEmpty {
            let (change, written) = await change(to: text, by: pieces, in: place)
            guard await write(change, to: written, in: place, id: id) else { return false }
        }
        shared.withLock { state in
            guard state.dictation?.id == id, state.openMic.partial == nil, state.dictation?.waiting.isEmpty == true else { return }
            emit(.dictation(""))
        }
        guard ends else { return true }
        endDictation(.said)
        return false
    }

    /// What `pieces` change, and the text after it. What is not found before the cursor is not taken away: the words said with it are written all the same.
    private func change(to text: DictatedText, by pieces: [DictatedPiece], in place: DictationPlace) async -> (DictatedText.Change, DictatedText) {
        var after = text
        let change = after.apply(pieces)
        if change == .deleteWordBefore, place.hasSelection { return (.unsure, text) }
        guard case .edit(let deleting, _) = change, deleting > 0 else { return (change, after) }
        let going = String(text.text.suffix(deleting))
        if var before = place.before, !place.hasSelection {
            if before.hasSuffix(going) { return (change, after) }
            // The app may be late in telling what it was given: what it made of the text counts once it says so twice.
            for _ in 0..<timing.dictationReads {
                await timing.sleep(timing.dictationReadMs)
                guard let now = await textBefore(place) else { break }
                if now.hasSuffix(going) { return (change, after) }
                var found = text
                if now == before, found.follow(now, strictly: false) { return (found.apply(pieces), found) }
                before = now
            }
        } else if place.before == nil, deleting <= text.typed, place.shows(going) {
            return (change, after)
        }
        let words = pieces.filter { [.newLine, .newParagraph].contains($0) || $0.isText }
        guard !words.isEmpty else { return (.unsure, text) }
        emit(.voiceNotice(Messages.dictationNotRemoved))
        after = text
        return (after.apply(words), after)
    }

    /// `text`: what it will have written once `change` is made.
    private func write(_ change: DictatedText.Change, to text: DictatedText, in place: DictationPlace, id: Int) async -> Bool {
        var actions: [Action] = []
        switch change {
        case .nothing:
            emit(.voiceNotice(Messages.dictationNothingToDelete))
            return true
        case .unsure:
            emit(.voiceNotice(Messages.dictationNotRemoved))
            return true
        case .deleteWordBefore:
            actions = [.key(KeyChord(modifiers: [.alt], key: "delete"))]
        case .edit(let deleting, let typing):
            // By the rules alone: what is dictated goes to no model.
            let said = typing.replacingOccurrences(of: "\n", with: " ")
            if !said.allSatisfy(\.isWhitespace) {
                let context = GateContext(
                    utterance: said, appName: place.table.appName, bundleID: place.table.bundleID, holdsDraft: true, pageHost: place.table.pageHost,
                    choosesFile: place.table.choosesFile, windowTitle: place.table.windowTitle
                )
                switch await SafetyGate(policy: deps.gate.policy).evaluate(.type(element: nil, text: said), target: place.field, context: context) {
                case .allow: break
                case .deny(let reason), .confirm(let reason):
                    emit(.voiceNotice(Messages.dictationNotWritten(reason)))
                    return true
                }
            }
            actions = Array(repeating: .key(KeyChord(modifiers: [], key: "delete")), count: deleting)
            for (index, line) in typing.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                if index > 0, let lineBreak = place.lineBreak { actions.append(.key(lineBreak)) }
                if !line.isEmpty { actions.append(.type(element: nil, text: String(line))) }
            }
        }
        takeNumbersAway()
        // Before it is there: stopped halfway, a part of it is.
        noteDictated(text.text, in: place, id: id)
        for action in actions {
            guard !Task.isCancelled, shared.withLock({ $0.dictation?.id == id }) else { return false }
            let outcome = await deps.actor.perform(action, snapshot: place.table)
            guard outcome == .ok else {
                guard !Task.isCancelled else { return false }
                switch outcome {
                case .failed where SecureInputProbe.isRefusal(outcome): endDictation(.password)
                case .failed(let why): endDictation(.failed(why))
                default: endDictation(.anotherField)
                }
                return false
            }
        }
        shared.withLock { state in
            guard state.dictation?.id == id else { return }
            state.dictation?.text = text
            // What stands before the cursor now, only the app knows.
            if change == .deleteWordBefore { state.dictation?.isUnsure = true }
            state.typedEnd = TypedEnd(text.text, in: place.table, field: place.field)
        }
        return true
    }

    // MARK: - The field

    /// The field as it is now.
    private struct DictationPlace {
        let table: UISnapshot
        let field: UIElement?
        /// `FocusedField.identity`.
        let identity: Int?
        /// The end of the text before the cursor; nil: the app does not say.
        let before: String?
        /// Something is selected: a key that deletes takes that first.
        let hasSelection: Bool
        let lineBreak: KeyChord?

        /// The cursor is where the dictation left it. An app may break lines, shape quotes and put accents its own way.
        func isRightAfter(_ dictated: DictatedText) -> Bool {
            func plain(_ text: some StringProtocol) -> String { String(text.filter { !$0.isWhitespace }).replacingOccurrences(of: "’", with: "'") }
            guard let before, !dictated.text.isEmpty else { return false }
            let (end, own) = (plain(before), plain(dictated.text))
            if !end.isEmpty, end.hasSuffix(own) || own.hasSuffix(end) { return true }
            var found = dictated
            return found.follow(before, strictly: true)
        }

        /// True also when the field shows nothing, or only the beginning of a long text. It shows every space and line break as one space.
        func shows(_ text: String) -> Bool {
            guard let value = field?.value, !value.hasSuffix("…") else { return true }
            func plain(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            return plain(value).contains(plain(text))
        }
    }

    private enum FieldLook {
        case there(DictationPlace), behindOwnWindow, gone(DictationEnd)
    }

    private func lookAtField(_ known: DictationField) async -> FieldLook {
        if let why = stopsDictating() { return .gone(why) }
        var read = try? await deps.ui.snapshot(maxElements: timing.maxElements)
        // An app that is busy for a moment does not answer: the sentence waits.
        for wait in timing.dictationRetryMs where read == nil && !Task.isCancelled {
            await timing.sleep(wait)
            read = try? await deps.ui.snapshot(maxElements: timing.maxElements)
        }
        guard let table = read else { return .gone(.unreadable) }
        if TurnRun.isOwnWindow(table) { return .behindOwnWindow }
        guard table.bundleID == known.bundleID else { return .gone(.anotherApp(table.appName)) }
        let field = TargetResolver.focusedElement(in: table)
        var now: FocusedField?
        if case .field(let read)? = await (deps.ui as? any FocusedFieldReading)?.focusedField(of: known.bundleID, maxCharacters: 0) { now = read }
        if field?.secure == true || now?.isSecure == true { return .gone(.password) }
        let isSame = known.isSame(as: DictationField(table, field: field, identity: now?.identity))
        let context = GateContext(utterance: "", appName: table.appName, bundleID: table.bundleID, pageHost: table.pageHost, windowTitle: table.windowTitle)
        guard isSame else { return .gone(.anotherField) }
        if let refusal = deps.gate.dictationRefusal(into: field, context: context) { return .gone(.refused(refusal, app: table.appName)) }
        let isEmpty = field?.value.map { $0.allSatisfy(\.isWhitespace) } == true
        return .there(DictationPlace(
            table: table, field: field, identity: now?.identity, before: now?.before ?? (isEmpty ? "" : nil), hasSelection: now?.hasSelection == true,
            lineBreak: deps.gate.lineBreak(in: field, context: context)
        ))
    }

    /// Read again, in the same field.
    private func textBefore(_ place: DictationPlace) async -> String? {
        guard case .field(let now)? = await (deps.ui as? any FocusedFieldReading)?.focusedField(of: place.table.bundleID, maxCharacters: 0),
              now.identity == place.identity, !now.isSecure, !now.hasSelection else { return nil }
        return now.before
    }

    // MARK: - What a later send would send

    private func noteDictated(_ text: String, in place: DictationPlace, id: Int) {
        shared.withLock { state in
            guard let draft = state.dictation?.draft, state.dictation?.id == id else { return }
            state.dictated.removeAll { $0.id == draft }
            state.dictatedTraces.removeAll { $0.draft == draft }
            state.dictatedTraces += DictatedTrace(text, draft: draft, in: place.table.bundleID).map { [$0] } ?? []
            guard !text.allSatisfy(\.isWhitespace) else { return }
            state.dictated.append(DictatedDraft(
                id: draft,
                draft: Draft(text: text, field: place.field.map { TypedRunAnchor(table: place.table, element: $0) }, place: DraftPlace(place.table)),
                place: FieldPlace(place.table, field: place.field)
            ))
            state.dictated.removeFirst(max(0, state.dictated.count - Self.maxDictatedDrafts))
        }
    }

    /// Those left in the app and on the page of `table`, but for the ones whose field shows itself empty: sent, or deleted.
    func dictatedDrafts(on table: UISnapshot) -> [Draft] {
        let here = DraftPlace(table)
        return shared.withLock { state in
            guard !state.dictated.isEmpty else { return [] }
            state.dictated.removeAll { dictated in
                dictated.draft.place.matches(here) && table.elements.contains { element in
                    element.value.map { $0.allSatisfy(\.isWhitespace) } == true && FieldPlace(table, field: element).isSame(as: dictated.place)
                }
            }
            return state.dictated.map(\.draft).filter { $0.place.matches(here) }
        }
    }

    /// What was sent, with the owner's approval.
    func forgetDictated(on table: UISnapshot) {
        let here = DraftPlace(table)
        shared.withLock { $0.dictated.removeAll { $0.draft.place.matches(here) } }
    }
}
