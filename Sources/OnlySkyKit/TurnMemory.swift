// OnlySkyKit — the session's short memory of its last turns: what the owner asked,
// what OnlySky did and how each turn ended, so a follow-up («Amazon» after «Dove vuoi cercare?», «continua»
// after a limit) reaches the planner together with what it refers to.
//
// OnlySky writes it from its own records only: the utterance (the owner's words), the route, one summary per
// performed action made from the `Action` and the target's role and label (typed text only as a character
// count, never a field's value nor any other screen text), how the turn ended, the instructions the owner spoke
// while it ran, and OnlySky's reply (clipped to `maxReplyLength`), so a conversation keeps its thread. Held in
// memory by the session, never journaled nor written to disk; at most `maxTurns` turns, and only the ones that
// ended in the last `maxAge` seconds are used.
import Foundation
import OnlySkyContract
import OnlySkyCore

/// How a turn ended, as the note says it.
enum TurnEnding: Equatable, Sendable {
    case done
    /// The turn ended with a question for the owner: the next utterance is the answer.
    case asked(String)
    /// Cancelled (the owner, a new command, a limit).
    case stopped(String)
    case failed(String)
}

/// One remembered turn. Texts are clipped on the way in.
struct TurnNote: Equatable, Sendable {
    /// Whole (`TurnMemory.maxRequestLength`): «continua» goes on with all of it.
    let utterance: String
    /// `Route.name`, "" when the turn ended before it was routed.
    let route: String
    /// One line per performed action (`ActionSummary`), in order.
    let actions: [String]
    let ending: TurnEnding
    /// A step, time or spend limit ended it: «continua» picks it up again.
    let stoppedByLimit: Bool
    let endedAt: Date
    /// OnlySky's reply (an answer, a summary), when it says more than the ending; at most `maxReplyLength`.
    let reply: String?
    /// The owner's instructions spoken while it ran, oldest first (each clipped like the utterance).
    let instructions: [String]
    /// False for a sentence admitted only as talk, whatever came of it (`Admission.talk`, `.look`).
    let isRequest: Bool
    /// The sentence, whole, that the turn offered to look at the screen for, or was looking for when it was cut short
    /// (`stoppedByLimit`): `offerAnswer` says what lets it look.
    let look: String?
    /// What its reply left open for the owner (`ReplyClosing`).
    let closing: ReplyClosing?
    /// An alert had started it (`Session+Alerts`).
    let isFromAlert: Bool

    init(
        utterance: String, route: String, actions: [String], ending: TurnEnding, stoppedByLimit: Bool, endedAt: Date,
        reply: String? = nil, instructions: [String] = [], isRequest: Bool = true, look: String? = nil, closing: ReplyClosing? = nil, isFromAlert: Bool = false
    ) {
        self.isFromAlert = isFromAlert
        self.isRequest = isRequest
        self.look = look
        self.closing = closing
        self.utterance = TurnMemory.clip(utterance, TurnMemory.maxRequestLength)
        self.route = TurnMemory.clip(route, 20)
        self.actions = actions
        self.reply = reply.map { TurnMemory.clipReply($0, leavesOpen: closing != nil) }.flatMap { $0.isEmpty ? nil : $0 }
        self.instructions = instructions.map { TurnMemory.clip($0, TurnMemory.maxTextLength) }.filter { !$0.isEmpty }
        switch ending {
        case .done: self.ending = .done
        case .asked(let question): self.ending = .asked(TurnMemory.clip(question, TurnMemory.maxTextLength))
        case .stopped(let reason): self.ending = .stopped(TurnMemory.clip(reason, TurnMemory.maxTextLength))
        case .failed(let reason): self.ending = .failed(TurnMemory.clip(reason, TurnMemory.maxTextLength))
        }
        self.stoppedByLimit = stoppedByLimit
        self.endedAt = endedAt
    }
}

struct TurnMemory: Sendable {
    static let maxTurns = 8
    /// Only turns that ended at most this many seconds ago are used (10 minutes).
    static let maxAge: TimeInterval = 600
    /// The utterance, a question and a reason are each clipped to this many characters in the note.
    static let maxTextLength = 200
    /// But the utterance of the task that «continua» goes on with, to this many.
    static let maxTaskLength = 1_000
    /// What is kept of an utterance.
    static let maxRequestLength = 4_000
    /// OnlySky's reply is clipped to this many characters (the journal's own bound).
    static let maxReplyLength = 300
    /// The same in a turn told in brief.
    static let maxBriefReplyLength = 100
    /// The action summaries listed per turn (the last ones; the earlier ones are counted).
    static let maxActionsPerTurn = 10
    /// The whole note: the oldest turns are dropped until it fits (the planner clips it again, with `Messages.drawnNow` before it, to 2600).
    static let maxNoteLength = 1_400

    private(set) var notes: [TurnNote] = []

    mutating func append(_ note: TurnNote) {
        notes.append(note)
        if notes.count > Self.maxTurns { notes.removeFirst(notes.count - Self.maxTurns) }
    }

    mutating func clear() {
        notes.removeAll()
    }

    /// The remembered turns that ended within `maxAge` of `now`, oldest first.
    func recent(now: Date) -> [TurnNote] {
        notes.filter { now.timeIntervalSince($0.endedAt) <= Self.maxAge }
    }

    /// The latest recent turn, talk too. An alert that was told or set meanwhile answers nothing that it left open.
    func last(now: Date) -> TurnNote? { recent(now: now).last { $0.route != Session.alertRouteName } }

    /// The latest recent turn that was not talk: what was chatted since, or beside it, changes nothing of how it ended, nor does an alert that was told.
    func latestTask(now: Date) -> TurnNote? {
        recent(now: now).last { $0.route != Session.talkRouteName && $0.route != Session.alertRouteName }
    }

    /// The recent turns that one starting now with `utterance` goes on with, oldest first: those whose question it answers, or the task that
    /// «continua» picks up.
    func goingOn(_ utterance: String, now: Date) -> [TurnNote] {
        let turns = recent(now: now).filter { $0.route != Session.talkRouteName && $0.route != Session.alertRouteName }
        let asking = turns.reversed().prefix { if case .asked = $0.ending { true } else { false } }
        if !asking.isEmpty { return asking.reversed() }
        guard Self.isContinuation(utterance), let task = Self.taskGoingOn(turns) else { return [] }
        return Array(turns[task...])
    }

    /// What «continua» goes on with: the latest recent task's request.
    func taskGoingOn(now: Date) -> String? {
        let turns = recent(now: now)
        return Self.taskGoingOn(turns).map { turns[$0].utterance }
    }

    /// Its index; the turns after it only went on with it.
    private static func taskGoingOn(_ turns: [TurnNote]) -> Int? {
        turns.lastIndex { $0.route != Session.talkRouteName && $0.isRequest && !isContinuation($0.utterance) }
    }

    /// The question the latest recent task ended with, if it asked one.
    func pendingQuestion(now: Date) -> String? {
        guard let last = latestTask(now: now), case .asked(let question) = last.ending else { return nil }
        return question
    }

    /// The latest recent task was ended by a step, time or spend limit; a look is not picked up as a task
    /// (`offerAnswer`).
    func lastStoppedByLimit(now: Date) -> Bool {
        guard let last = latestTask(now: now) else { return false }
        return last.stoppedByLimit && last.isRequest
    }

    /// How long «continua» still takes that task up; nil when it does not.
    func pausedTaskLeft(now: Date) -> TimeInterval? {
        guard lastStoppedByLimit(now: now), let last = latestTask(now: now) else { return nil }
        return Self.maxAge - now.timeIntervalSince(last.endedAt)
    }

    /// What `utterance` answers to the offer to look at the screen that ended the latest turn, at most `window`
    /// seconds ago: a plain yes or no, nothing else. After a look that was cut short, «continua» looks again.
    func offerAnswer(_ utterance: String, window: TimeInterval, now: Date) -> OfferAnswer? {
        guard let last = last(now: now), let sentence = last.look else { return nil }
        if last.stoppedByLimit { return Self.isContinuation(utterance) ? .look(sentence) : nil }
        guard now.timeIntervalSince(last.endedAt) <= window else { return nil }
        if Conversation.isPlainYes(utterance) { return .look(sentence) }
        return Conversation.isRefusal(utterance) ? .declined : nil
    }

    /// The note for the planner's `context:`: the recent turns, oldest first, three lines each; nil with
    /// none. Kept to `maxNoteLength` characters by telling the oldest turns in brief, then by dropping them: what the
    /// owner said is the last thing to go (the app they were working in must outlive one long task).
    func context(now: Date) -> String? {
        var turns = recent(now: now)
        guard !turns.isEmpty else { return nil }
        var brief = 0
        while true {
            let text = Self.render(turns, brief: brief, now: now)
            if text.count <= Self.maxNoteLength || turns.count == 1 { return Self.clipLines(text, Self.maxNoteLength) }
            if brief < turns.count - 1 {
                brief += 1
            } else {
                turns.removeFirst()
                brief -= 1
            }
        }
    }

    /// The first `brief` turns with the apps they opened for their actions and a shorter reply.
    static func render(_ turns: [TurnNote], brief: Int = 0, now: Date) -> String {
        let task = taskGoingOn(turns)
        return turns.enumerated().map { index, note in
            let isBrief = index < brief
            let utterance = clip(note.utterance, index == task ? maxTaskLength : maxTextLength)
            var lines = [
                tr("Turno \(index + 1) di \(turns.count) (\(age(of: note, now: now))): «\(utterance)» — percorso: ",
                    "Turn \(index + 1) of \(turns.count) (\(age(of: note, now: now))): “\(utterance)” — route: ")
                    + (note.route.isEmpty ? tr("nessuno", "none") : note.route) + (note.isRequest ? "" : " (\(noRequestNote))"),
            ]
            if !note.instructions.isEmpty {
                lines.append(tr("istruzioni durante il turno: ", "instructions during the turn: ")
                    + note.instructions.map { tr("«\($0)»", "“\($0)”") }.joined(separator: "; "))
            }
            lines.append(tr("azioni: ", "actions: ") + (isBrief ? briefActionsLine(note.actions) : actionsLine(note.actions)))
            lines.append(tr("esito: \(endingText(note.ending))", "outcome: \(endingText(note.ending))"))
            if let reply = note.reply.map({ isBrief ? clip($0, maxBriefReplyLength) : $0 }) {
                lines.append(tr("risposta di OnlySky: «\(reply)»", "OnlySky’s reply: “\(reply)”"))
            }
            return lines.joined(separator: "\n")
        }.joined(separator: "\n")
    }

    /// Said of a sentence admitted only as talk, so that no later turn takes it for something to do.
    static var noRequestNote: String {
        tr("solo conversazione: non è una richiesta di fare qualcosa",
           "conversation only: not a request to do anything")
    }

    private static func age(of note: TurnNote, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(note.endedAt))
        return seconds < 60 ? tr("meno di un minuto fa", "less than a minute ago") : tr("\(Int(seconds / 60)) min fa", "\(Int(seconds / 60)) min ago")
    }

    static func actionsLine(_ actions: [String]) -> String {
        guard !actions.isEmpty else { return tr("nessuna", "none") }
        let shown = actions.suffix(maxActionsPerTurn)
        let earlier = actions.count - shown.count
        let prefix = earlier > 0 ? tr("…(\(earlier) \(earlier == 1 ? "precedente" : "precedenti")); ", "…(\(earlier) earlier); ") : ""
        return prefix + shown.joined(separator: "; ")
    }

    /// The apps opened, each once, and how many other actions.
    private static func briefActionsLine(_ actions: [String]) -> String {
        guard !actions.isEmpty else { return tr("nessuna", "none") }
        var opened: [String] = []
        for action in actions where ActionSummary.isOpenedApp(action) && !opened.contains(action) { opened.append(action) }
        let others = actions.count(where: { !ActionSummary.isOpenedApp($0) })
        return (opened + (others > 0 ? [opened.isEmpty ? "\(others)" : tr("…(\(others) altre)", "…(\(others) more)")] : [])).joined(separator: "; ")
    }

    private static func endingText(_ ending: TurnEnding) -> String {
        switch ending {
        case .done: return tr("fatto", "done")
        case .asked(let question): return tr("chiesto «\(question)»", "asked “\(question)”")
        case .stopped(let reason): return tr("fermato: \(reason)", "stopped: \(reason)")
        case .failed(let reason): return tr("non riuscito: \(reason)", "failed: \(reason)")
        }
    }

    // MARK: - Follow-ups

    /// What the owner says to pick up a task a limit stopped («continua»), normalized. «vai avanti» is
    /// left out: it is the grammar's "history forward".
    static let continuationPhrases: Set<String> = [
        "continua", "continua pure", "prosegui", "prosegui pure", "riprendi",
    ]

    static func isContinuation(_ utterance: String) -> Bool {
        let said = TextNormalizer.normalize(utterance)
        return continuationPhrases.contains(said) || EnglishPhrases.continuations.contains(said)
    }

    // MARK: - Text

    /// `reply` after what was `told` before it, as one text of at most `maxReplyLength` characters: when they do not all
    /// fit the newest ones stay, the last that has some room clipped. nil when there is none.
    static func reply(told: [String], reply: String?) -> String? {
        let texts = (told.last == reply ? Array(told.dropLast()) : told) + [reply].compactMap { $0 }
        guard var kept = texts.last else { return nil }
        for text in texts.dropLast().reversed() {
            let room = maxReplyLength - kept.count - 1
            guard room >= minClippedLength else { break }
            kept = clip(text, room) + " " + kept
        }
        return kept
    }

    /// `reply` in at most `maxReplyLength` characters; when it `leavesOpen` something, its end stays: the next «sì» refers to it.
    static func clipReply(_ reply: String, leavesOpen: Bool) -> String {
        let whole = clip(reply, .max)
        guard leavesOpen, whole.count > maxReplyLength, let end = ReplyClosing.text(of: whole), whole.count > end.count else {
            return clip(whole, maxReplyLength)
        }
        let kept = clip(end, maxReplyLength / 2)
        return clip(String(whole.dropLast(end.count)), maxReplyLength - kept.count - 1) + " " + kept
    }

    /// An older text is dropped rather than clipped to fewer characters than this.
    private static let minClippedLength = 40

    /// On one line (control characters and line breaks as spaces, runs of spaces collapsed), trimmed, and at
    /// most `maxLength` characters ("…" included).
    static func clip(_ text: String, _ maxLength: Int) -> String {
        let flat = String(text.unicodeScalars.map { scalar -> Character in
            CharacterSet.controlCharacters.contains(scalar) || CharacterSet.newlines.contains(scalar) ? " " : Character(scalar)
        })
        let single = flat.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        return single.count > maxLength ? String(single.prefix(max(0, maxLength - 1))) + "…" : single
    }

    /// Line breaks kept: at most `maxLength` characters ("…" included).
    static func clipLines(_ text: String, _ maxLength: Int) -> String {
        text.count > maxLength ? String(text.prefix(max(0, maxLength - 1))) + "…" : text
    }
}

/// One line per performed action, for the note: built from the `Action` and the target's role and label.
enum ActionSummary {
    /// A target's label, an app name: at most this many characters.
    static let maxLabelLength = 40
    /// How the line of an opened app starts; a remembered line keeps the language it was written in (`isOpenedApp`).
    static var openedApp: String { tr("aperta app ", "opened app ") }

    static func isOpenedApp(_ line: String) -> Bool {
        AppLanguage.allCases.contains { language in AppLanguage.$forced.withValue(language) { line.hasPrefix(openedApp) } }
    }

    /// What a turn did, entry by entry: typing into the same place merges into one count.
    enum Entry: Equatable, Sendable {
        case typed(count: Int, into: String?)
        case other(String)

        var line: String {
            switch self {
            case .typed(let count, let label):
                let amount = count == 1 ? tr("1 carattere", "1 character") : tr("\(count) caratteri", "\(count) characters")
                return label.map { tr("scritto \(amount) in «\($0)»", "typed \(amount) in “\($0)”") } ?? tr("scritto \(amount)", "typed \(amount)")
            case .other(let line):
                return line
            }
        }
    }

    /// nil for what does nothing on the screen (`wait`, `say`, `ask`, `escalate`, `done`). `dropTarget`: what
    /// lay under a drag's drop point; `dropApp`: whose it was, when not the app in front's.
    static func entry(for action: Action, target: UIElement?, dropTarget: UIElement? = nil, dropApp: String? = nil) -> Entry? {
        switch action {
        case .open(let app):
            return .other("\(openedApp)\(TurnMemory.clip(app, maxLabelLength))")
        case .key(let chord):
            if let sound = SoundKey(action) { return .other(tr("fatto: \(sound.toDo)", "done: \(sound.toDo)")) }
            if let button = WindowButton(action) { return .other(tr("fatto: \(button.toDo)", "done: \(button.toDo)")) }
            // A printable key types one character: counted, never shown (a password typed key by key).
            if TurnRun.typedCharacter(chord) != nil { return .typed(count: 1, into: label(of: target)) }
            return .other(tr("premuto \(chordText(chord))", "pressed \(chordText(chord))"))
        case .type(_, let text):
            return .typed(count: text.count, into: label(of: target))
        case .press, .clickElement, .clickPoint:
            return .other(click(tr("clic", "click"), on: target))
        case .pointerClick(_, _, let button, let count, let modifiers):
            return .other(click(ActionWords.clickName(button: button, count: count), on: target) + held(modifiers))
        case .drag:
            let name = dropApp.map { TurnMemory.clip($0, maxLabelLength) }
            let (app, into) = (name.map { " in \($0)" } ?? "", name.map { tr(" in \($0)", " into \($0)") } ?? "")
            switch (label(of: target), label(of: dropTarget)) {
            case let (item?, drop?): return .other(tr("trascinato «\(item)» su «\(drop)»", "dragged “\(item)” onto “\(drop)”") + app)
            case let (item?, nil): return .other(tr("trascinato «\(item)»", "dragged “\(item)”") + into)
            case let (nil, drop?): return .other(tr("trascinamento su «\(drop)»", "dragged onto “\(drop)”") + app)
            case (nil, nil): return .other(tr("trascinamento", "dragged") + into)
            }
        case .stroke(let points, _, _, let modifiers):
            return .other((points.count > 1 ? tr("tracciato un tratto", "drew a stroke") : click(tr("pressione prolungata", "press and hold"), on: target)) + held(modifiers))
        case .movePointer:
            if let name = label(of: target) { return .other(tr("puntatore portato su «\(name)»", "pointer moved to “\(name)”")) }
            return .other(tr("puntatore spostato", "pointer moved"))
        case .holdKey(let chord, _):
            let key = TurnRun.typedCharacter(chord) == nil ? chordText(chord) : tr("un tasto", "a key")
            return .other(tr("tenuto premuto \(key)", "held down \(key)"))
        case .scroll(let direction, _, let modifiers):
            return .other(tr("scorso \(directionText(direction))", "scrolled \(directionText(direction))") + held(modifiers))
        case .wait, .say, .ask, .escalate, .done:
            return nil
        }
    }

    private static func held(_ modifiers: Set<Modifier>) -> String {
        modifiers.isEmpty ? "" : tr(" tenendo premuto \(ActionWords.modifierSymbols(modifiers))", " while holding \(ActionWords.modifierSymbols(modifiers))")
    }

    /// «clic su «Salva»», «doppio clic su un elemento senza nome (pulsante)», «clic destro in un punto dello
    /// schermo».
    private static func click(_ verb: String, on target: UIElement?) -> String {
        if let name = label(of: target) { return tr("\(verb) su «\(name)»", "\(verb) on “\(name)”") }
        if let role = target.map({ ClickTarget.roleName($0.role) }) {
            return tr("\(verb) su un elemento senza nome (\(role))", "\(verb) on an unnamed element (\(role))")
        }
        return tr("\(verb) in un punto dello schermo", "\(verb) at a point on the screen")
    }

    /// Adds `entry` to `entries`, merging consecutive typing into the same place.
    static func append(_ entry: Entry, to entries: inout [Entry]) {
        if case .typed(let count, let label) = entry, case .typed(let previous, let previousLabel)? = entries.last,
           label == previousLabel {
            entries[entries.count - 1] = .typed(count: previous + count, into: label)
        } else {
            entries.append(entry)
        }
    }

    /// The target's label on one line, clipped; nil when it has none.
    private static func label(of target: UIElement?) -> String? {
        guard let target else { return nil }
        let label = TurnMemory.clip(target.label, maxLabelLength)
        return label.isEmpty ? nil : label
    }

    static func directionText(_ direction: ScrollDirection) -> String {
        switch direction {
        case .up: return tr("su", "up")
        case .down: return tr("giù", "down")
        case .left: return tr("a sinistra", "left")
        case .right: return tr("a destra", "right")
        }
    }

    /// Modifiers in the order macOS menus show them (⌃⌥⇧⌘), then the key: «⌘T», «⌘⇧Z», «Invio».
    static func chordText(_ chord: KeyChord) -> String {
        var text = chord.modifiers.contains(.fn) ? "fn " : ""
        let symbols: [(Modifier, String)] = [(.ctrl, "⌃"), (.alt, "⌥"), (.shift, "⇧"), (.cmd, "⌘")]
        for (modifier, symbol) in symbols where chord.modifiers.contains(modifier) { text += symbol }
        return text + keyText(chord.key)
    }

    private static var keyNames: [String: String] { AppLanguage.current == .italian ? italianKeyNames : englishKeyNames }

    private static let italianKeyNames: [String: String] = [
        "return": "Invio", "enter": "Invio", "tab": "Tab", "escape": "Esc", "esc": "Esc", "space": "Spazio",
        "delete": "Cancella", "backspace": "Cancella", "forwarddelete": "Canc", "up": "↑", "down": "↓",
        "left": "←", "right": "→", "home": "Inizio", "end": "Fine", "pageup": "Pagina su", "pagedown": "Pagina giù",
    ]

    /// As a Mac's own keyboard and menus call them.
    private static let englishKeyNames: [String: String] = [
        "return": "Return", "enter": "Return", "tab": "Tab", "escape": "Esc", "esc": "Esc", "space": "Space",
        "delete": "Delete", "backspace": "Delete", "forwarddelete": "Forward Delete", "up": "↑", "down": "↓",
        "left": "←", "right": "→", "home": "Home", "end": "End", "pageup": "Page Up", "pagedown": "Page Down",
    ]

    private static func keyText(_ key: String) -> String {
        let lowered = key.lowercased()
        if let name = keyNames[lowered] { return name }
        return TurnMemory.clip(key.count <= 3 ? key.uppercased() : key, 20)
    }
}
