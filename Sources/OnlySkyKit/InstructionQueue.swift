// OnlySkyKit — the instructions the owner speaks to the open microphone, or types, while a turn runs: accepted, then
// delivered once to the running planner (`PlannerHost.pendingInstructions()`), passed on as the next turn, or
// discarded when the owner stops, pauses or takes over the turn, when the turn ends any way but normally, or when
// one waited longer than `maxAge`. Each one is journaled once, in the record of the turn it was heard during. Held
// by the session in memory; ignored speech never gets here.
//
// `epoch` counts the discards and new commands: a sentence still being judged when one happens is dropped when its
// verdict arrives (`Session.queueInstruction(_:ticket:)`).
import Foundation

/// One accepted instruction, from acceptance until it is journaled and no longer pending.
struct QueuedInstruction: Sendable {
    let text: String
    let heardAt: Date
    /// The turn running when it was heard (its record lists it); nil when none was registered yet, or when it
    /// came after that turn's record was written (the next record written lists it).
    var owner: ObjectIdentifier?
    /// nil while pending (neither delivered, passed on, nor discarded).
    var delivery: JournalInstruction.Delivery?
    /// Already listed in a turn record.
    var journaled = false
}

struct InstructionQueue: Sendable {
    /// At most this many instructions wait; a further one is dropped (the oldest are kept).
    static let maxPending = 5
    /// Each instruction is clipped to this many characters (the planner's own bound per utterance).
    static let maxLength = 500
    /// One never delivered that waited longer than this (seconds) when a turn would take it is dropped, never
    /// injected into an unrelated turn.
    static let maxAge: TimeInterval = 60

    private(set) var items: [QueuedInstruction] = []
    /// Bumped by every discard (stop, takeover, kill switch, pause, session stop) and every new command.
    private(set) var epoch = 0
    /// As `epoch`, without the discards that only follow from a turn ending: what the owner did.
    private(set) var ownerActs = 0

    /// Pending instructions, oldest first.
    var pending: [QueuedInstruction] { items.filter { $0.delivery == nil } }
    var hasPending: Bool { items.contains { $0.delivery == nil } }

    /// Queues `text` (already clipped); false when `maxPending` already wait.
    mutating func add(_ text: String, heardAt: Date, owner: ObjectIdentifier?) -> Bool {
        guard pending.count < Self.maxPending else { return false }
        items.append(QueuedInstruction(text: text, heardAt: heardAt, owner: owner))
        return true
    }

    /// Every pending instruction no older than `maxAge` at `now`, oldest first, now delivered to the planner (the
    /// older ones are discarded).
    mutating func deliverAll(now: Date) -> [String] {
        dropExpired(now: now)
        var texts: [String] = []
        for index in items.indices where items[index].delivery == nil {
            items[index].delivery = .planner
            texts.append(items[index].text)
        }
        prune()
        return texts
    }

    /// `deliverAll` would give something at `now`.
    func hasDeliverable(now: Date) -> Bool {
        items.contains { $0.delivery == nil && now.timeIntervalSince($0.heardAt) <= Self.maxAge }
    }

    /// What `deliverAll` would give at `now`, oldest first; nothing changes.
    func deliverable(now: Date) -> [String] {
        items.filter { $0.delivery == nil && now.timeIntervalSince($0.heardAt) <= Self.maxAge }.map(\.text)
    }

    /// The oldest pending instruction no older than `maxAge` at `now`, now passed on as the next turn (the older
    /// ones are discarded).
    mutating func takeNext(now: Date) -> QueuedInstruction? {
        dropExpired(now: now)
        guard let index = items.firstIndex(where: { $0.delivery == nil }) else { return nil }
        items[index].delivery = .nextTurn
        let item = items[index]
        prune()
        return item
    }

    /// Every pending instruction is dropped (stop word, kill switch, pause, the owner taking over, a new command,
    /// a turn that did not end normally); a sentence still being judged is dropped too (`epoch`). Returns their
    /// texts, oldest first. `byTurnEnd`: a turn's own ending drops them, not the owner now.
    @discardableResult
    mutating func discardAll(byTurnEnd: Bool = false) -> [String] {
        epoch += 1
        if !byTurnEnd { ownerActs += 1 }
        var texts: [String] = []
        for index in items.indices where items[index].delivery == nil {
            items[index].delivery = .discarded
            texts.append(items[index].text)
        }
        prune()
        return texts
    }

    /// The planner took `texts` (`deliverAll`) but no model response answered them: pending again, as if never
    /// taken. Matched newest first among those delivered to the planner and not yet journaled.
    mutating func returnUndelivered(_ texts: [String]) {
        for text in texts {
            guard let index = items.lastIndex(where: { $0.delivery == .planner && !$0.journaled && $0.text == text }) else {
                continue
            }
            items[index].delivery = nil
        }
    }

    private mutating func dropExpired(now: Date) {
        for index in items.indices where items[index].delivery == nil
            && now.timeIntervalSince(items[index].heardAt) > Self.maxAge {
            items[index].delivery = .discarded
        }
    }

    /// The journal entries of the turn `owner` (and of instructions heard while no turn was registered): those
    /// still pending are listed as passed on to the next turn and stay pending.
    mutating func journal(for owner: ObjectIdentifier) -> [JournalInstruction] {
        var entries: [JournalInstruction] = []
        for index in items.indices where !items[index].journaled && (items[index].owner == owner || items[index].owner == nil) {
            items[index].journaled = true
            let item = items[index]
            entries.append(JournalInstruction(text: item.text, at: item.heardAt, delivery: item.delivery ?? .nextTurn))
        }
        prune()
        return entries
    }

    /// `owner` ended: what it did not list (heard after its record was written) goes in the next record.
    mutating func release(owner: ObjectIdentifier) {
        for index in items.indices where !items[index].journaled && items[index].owner == owner {
            items[index].owner = nil
        }
    }

    /// Forgets everything (the session stopped).
    mutating func clear() {
        epoch += 1
        ownerActs += 1
        items.removeAll()
    }

    private mutating func prune() {
        items.removeAll { $0.journaled && $0.delivery != nil }
    }

    /// One line, at most `maxLength` characters ("…" included).
    static func clip(_ text: String) -> String {
        TurnMemory.clip(text, maxLength)
    }
}
