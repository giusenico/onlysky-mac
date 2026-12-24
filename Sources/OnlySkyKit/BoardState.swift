// OnlySkyKit — what the session keeps of the live board (`Session+Board`): the diagram and what it was before each change, the words
// heard and not drawn yet, and the one request on its way. In memory only: nothing of it is journaled, logged or saved.
import Foundation
import OnlySkyCore

/// The sentence being spoken, as the board has read it so far.
struct BoardOpenSentence {
    let segment: Int
    var words: [String] = []
    /// How many of `words` are not expected to change.
    var settled = 0
    /// Nothing has been said since `words`: fewer of them are worth a request.
    var pauses = false
    /// Those already given to the model.
    var sent: [String] = []
}

struct BoardRequest {
    let id: Int
    let words: String
    var task: Task<Void, Never>?
    /// It changed the diagram: what was there before is in the history.
    var hasChanged = false
    /// Links written before their boxes.
    var early: [BoardDiagram.Link] = []
}

struct BoardState {
    /// New words that make a request while a sentence is still being spoken, and once it pauses.
    static let enoughWords = 6
    static let enoughWordsAtPause = 3
    /// The last words of a partial still change with the next one.
    static let unsettledWords = 2
    static let maxHistory = 40
    static let maxHeardLength = 1_500

    var status = BoardStatus()
    private(set) var history: [BoardDiagram] = []
    /// The end of what the model was given, already on the board.
    private(set) var drawn = ""
    /// Sentences that ended and were not given to the model yet.
    var waiting = ""
    var open: BoardOpenSentence?
    var request: BoardRequest?
    var requests = 0
    /// Requests that failed in a row.
    var failures = 0
    var lastChangeAt: Date
    /// Stops the drawing when nothing has changed for long.
    var watch: Task<Void, Never>?
    /// The microphone was off: the board switched it on, and gives it back.
    var startedListening = false

    init(now: Date) { lastChangeAt = now }

    var isDrawing: Bool { status.phase == .drawing }

    // MARK: - Words in

    /// One more reading of the sentence being spoken. One that is not over yet comes first: until then a newer one waits.
    mutating func hear(_ text: String, segment: Int, isSettled: Bool) {
        if let open, open.segment != segment { return }
        var sentence = open ?? BoardOpenSentence(segment: segment)
        sentence.words = Self.words(text)
        sentence.settled = isSettled ? sentence.words.count : max(0, sentence.words.count - Self.unsettledWords)
        sentence.pauses = isSettled
        open = sentence
    }

    /// The sentence is over, and `text` is all of it.
    mutating func close(_ text: String, segment: Int?) {
        var words = Self.words(text)
        if let open, open.segment == segment {
            words = Self.rest(of: words, after: open.sent)
            self.open = nil
        }
        add(words.joined(separator: " "))
    }

    /// The drawing stops while a sentence is being spoken: what was said of it until now still counts.
    mutating func closeOpenSentence() {
        guard let open else { return }
        self.open = nil
        add(Self.rest(of: Array(open.words.prefix(open.settled)), after: open.sent).joined(separator: " "))
    }

    mutating func add(_ words: String) {
        waiting = Self.joined(waiting, words)
    }

    /// What to draw next, if it is enough: all that waits, and what is settled of the sentence being spoken.
    mutating func take() -> (heard: String, words: String)? {
        var words = waiting
        if var sentence = open {
            let settled = Array(sentence.words.prefix(sentence.settled))
            let rest = Self.rest(of: settled, after: sentence.sent)
            if !rest.isEmpty, !waiting.isEmpty || rest.count >= (sentence.pauses ? Self.enoughWordsAtPause : Self.enoughWords) {
                words = Self.joined(words, rest.joined(separator: " "))
                sentence.sent = settled
                open = sentence
            }
        }
        guard !words.isEmpty else { return nil }
        waiting = ""
        return (drawn, words)
    }

    /// `words` are on the board.
    mutating func noteDrawn(_ words: String) {
        drawn = String(Self.joined(drawn, words).suffix(Self.maxHeardLength))
    }

    /// `words` could not be drawn: they go before what came since.
    mutating func giveBack(_ words: String) {
        waiting = Self.joined(words, waiting)
    }

    // MARK: - The diagram

    /// False when nothing changed. A link whose boxes are still to come waits for them.
    mutating func apply(_ edit: BoardEdit, now: Date) -> Bool {
        let before = status.diagram
        if case .link(let link) = edit, link.from != link.to, !Self.has([link.from, link.to], in: before) {
            request?.early.append(link)
            return false
        }
        guard status.diagram.apply(edit) else { return false }
        switch edit {
        case .node(let node):
            status.latest = node.id
            for link in request?.early ?? [] where Self.has([link.from, link.to], in: status.diagram) {
                status.diagram.apply(.link(link))
                request?.early.removeAll { $0.id == link.id }
            }
        case .link(let link): status.latest = link.to
        case .drop(let id) where status.latest == id: status.latest = nil
        case .drop, .title, .layout, .unlink: break
        }
        if request?.hasChanged != true { remember(before) }
        request?.hasChanged = true
        lastChangeAt = now
        return true
    }

    /// Back to before the last change. What was heard until now is not drawn again.
    mutating func undo(now: Date) -> Bool {
        dropRequest()
        guard let last = history.popLast() else { return false }
        show(last, now: now)
        return true
    }

    mutating func clear(now: Date) {
        dropRequest()
        waiting = ""
        if let words = open?.words { open?.sent = words }
        if !status.diagram.isEmpty { remember(status.diagram) }
        show(BoardDiagram(), now: now)
    }

    /// The request on its way is worth nothing any more, nor are its words.
    mutating func dropRequest() {
        request?.task?.cancel()
        request = nil
    }

    private mutating func show(_ diagram: BoardDiagram, now: Date) {
        drawn = ""
        status.diagram = diagram
        status.latest = nil
        status.canUndo = !history.isEmpty
        lastChangeAt = now
    }

    private mutating func remember(_ diagram: BoardDiagram) {
        history.append(diagram)
        if history.count > Self.maxHistory { history.removeFirst() }
        status.canUndo = true
    }

    private static func has(_ ids: [String], in diagram: BoardDiagram) -> Bool {
        ids.allSatisfy { id in diagram.nodes.contains { $0.id == id } }
    }

    // MARK: - Words

    static func words(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private static func joined(_ first: String, _ second: String) -> String {
        first.isEmpty || second.isEmpty ? first + second : first + " " + second
    }

    /// What `words`, a newer reading of the same sentence, has after `sent`. A newer reading may split or join words («c'è», «ce»), so the
    /// last ones sent are looked for near where they should end; when they are not there, their number decides.
    static func rest(of words: [String], after sent: [String]) -> [String] {
        guard !sent.isEmpty else { return words }
        let read = words.map(TextNormalizer.normalize)
        let given = sent.map(TextNormalizer.normalize)
        for length in stride(from: min(3, given.count), through: 1, by: -1) {
            let key = Array(given.suffix(length))
            for distance in 0...(length + 1) {
                for end in Set([given.count - distance, given.count + distance]).sorted(by: >) where end >= length && end <= read.count {
                    if Array(read[(end - length)..<end]) == key { return Array(words[end...]) }
                }
            }
        }
        return Array(words.dropFirst(sent.count))
    }
}
