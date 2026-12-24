// OnlySkyCore — the live board's diagram: boxes and links, and the one-line edits it is made of.
//
// The same small line language goes both ways: the diagram is written in it for the model that draws (`text`), and the model
// answers with edits in it (`BoardEdit(line:)`), one a line, applied as they arrive. Nothing else can come of an answer: a line that is
// no edit is dropped, and an edit only ever changes a box, a link, the title or the direction.
//
//   title Lancio del prodotto          node b step Prototipo        unlink a b
//   layout right                       link a b se approvata        drop b
//
// Bounds hold whatever is written: `maxNodes` boxes, `maxLinks` links, `maxLabelLength` characters a label. Labels are single
// lines of visible characters without "<" and ">" (the diagram travels between tags).
import Foundation

public struct BoardDiagram: Equatable, Sendable {
    /// Which way it grows.
    public enum Layout: String, CaseIterable, Sendable {
        case down, right
        /// Around the first box: ideas, topics.
        case map
    }

    public enum Kind: String, CaseIterable, Sendable {
        case step
        /// Where it begins or ends, or what a map is about.
        case start
        /// A question with more than one way out.
        case choice
        /// A thing: a document, a system, a person.
        case data
        /// A remark beside the rest.
        case note
    }

    public struct Node: Equatable, Identifiable, Sendable {
        public let id: String
        public var label: String
        public var kind: Kind

        public init(id: String, label: String, kind: Kind = .step) {
            self.id = id
            self.label = label
            self.kind = kind
        }
    }

    public struct Link: Equatable, Identifiable, Sendable {
        public let from: String
        public let to: String
        /// Empty: none.
        public var label: String

        public var id: String { "\(from)>\(to)" }

        public init(from: String, to: String, label: String = "") {
            self.from = from
            self.to = to
            self.label = label
        }
    }

    public static let maxNodes = 60
    public static let maxLinks = 120
    public static let maxLabelLength = 60
    public static let maxTitleLength = 80

    /// Empty: none yet.
    public private(set) var title = ""
    public private(set) var layout = Layout.down
    /// In the order they were added.
    public private(set) var nodes: [Node] = []
    /// In the order they were added; both ends are always in `nodes`.
    public private(set) var links: [Link] = []

    public init() {}

    public init(edits: [BoardEdit]) {
        for edit in edits { apply(edit) }
    }

    public var isEmpty: Bool { nodes.isEmpty && title.isEmpty }

    /// False when it changes nothing: already so, a box that is not there, or no room left.
    @discardableResult
    public mutating func apply(_ edit: BoardEdit) -> Bool {
        let before = self
        switch edit {
        case .title(let text):
            title = text
        case .layout(let wanted):
            layout = wanted
        case .node(let node):
            if let index = nodes.firstIndex(where: { $0.id == node.id }) {
                nodes[index] = node
            } else if nodes.count < Self.maxNodes {
                nodes.append(node)
            }
        case .link(let link):
            guard link.from != link.to, has(link.from), has(link.to) else { return false }
            if let index = links.firstIndex(where: { $0.id == link.id }) {
                links[index] = link
            } else if links.count < Self.maxLinks {
                links.append(link)
            }
        case .unlink(let from, let to):
            links.removeAll { $0.from == from && $0.to == to }
        case .drop(let id):
            nodes.removeAll { $0.id == id }
            links.removeAll { $0.from == id || $0.to == id }
        }
        return self != before
    }

    private func has(_ id: String) -> Bool {
        nodes.contains { $0.id == id }
    }

    /// The whole diagram as edits that would make it again.
    public var edits: [BoardEdit] {
        (title.isEmpty ? [] : [.title(title)]) + (nodes.isEmpty && layout == .down ? [] : [.layout(layout)])
            + nodes.map(BoardEdit.node) + links.map(BoardEdit.link)
    }

    /// The same, one a line.
    public var text: String {
        edits.map(\.line).joined(separator: "\n")
    }
}

public enum BoardEdit: Equatable, Sendable {
    case title(String)
    case layout(BoardDiagram.Layout)
    /// A new box, or the new words and kind of the box with that id.
    case node(BoardDiagram.Node)
    /// A new link, or the new label of the one between the same boxes.
    case link(BoardDiagram.Link)
    case unlink(from: String, to: String)
    /// The box and its links.
    case drop(String)

    static let maxIDLength = 24

    /// nil when `line` is no edit. A box's kind may be missing (then it is a step).
    public init?(line: String) {
        var rest = Substring(line.trimmingCharacters(in: .whitespaces))
        guard let verb = Self.word(&rest)?.lowercased() else { return nil }
        switch verb {
        case "title":
            let text = Self.label(rest, maxLength: BoardDiagram.maxTitleLength)
            guard !text.isEmpty else { return nil }
            self = .title(text)
        case "layout":
            guard let layout = Self.word(&rest).flatMap({ BoardDiagram.Layout(rawValue: $0.lowercased()) }) else { return nil }
            self = .layout(layout)
        case "node":
            guard let id = Self.id(&rest) else { return nil }
            var afterKind = rest
            var kind = BoardDiagram.Kind.step
            if let named = Self.word(&afterKind).flatMap({ BoardDiagram.Kind(rawValue: $0) }), !Self.label(afterKind).isEmpty {
                kind = named
                rest = afterKind
            }
            let text = Self.label(rest)
            guard !text.isEmpty else { return nil }
            self = .node(.init(id: id, label: text, kind: kind))
        case "link":
            guard let from = Self.id(&rest), let to = Self.id(&rest) else { return nil }
            self = .link(.init(from: from, to: to, label: Self.label(rest)))
        case "unlink":
            guard let from = Self.id(&rest), let to = Self.id(&rest) else { return nil }
            self = .unlink(from: from, to: to)
        case "drop":
            guard let id = Self.id(&rest) else { return nil }
            self = .drop(id)
        default:
            return nil
        }
    }

    public var line: String {
        switch self {
        case .title(let text): "title \(text)"
        case .layout(let layout): "layout \(layout.rawValue)"
        case .node(let node): "node \(node.id) \(node.kind.rawValue) \(node.label)"
        case .link(let link): link.label.isEmpty ? "link \(link.from) \(link.to)" : "link \(link.from) \(link.to) \(link.label)"
        case .unlink(let from, let to): "unlink \(from) \(to)"
        case .drop(let id): "drop \(id)"
        }
    }

    private static func word(_ rest: inout Substring) -> String? {
        rest = rest.drop(while: \.isWhitespace)
        let word = rest.prefix { !$0.isWhitespace }
        rest = rest.dropFirst(word.count)
        return word.isEmpty ? nil : String(word)
    }

    /// Letters, digits, "_" and "-" only: an id can never look like anything else in a line.
    private static func id(_ rest: inout Substring) -> String? {
        guard let word = word(&rest)?.lowercased(), word.count <= maxIDLength,
              word.unicodeScalars.allSatisfy({ ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "_" || $0 == "-" })
        else { return nil }
        return word
    }

    /// One line of visible characters, without quotes around it.
    static func label(_ text: some StringProtocol, maxLength: Int = BoardDiagram.maxLabelLength) -> String {
        var clean = String.UnicodeScalarView()
        for scalar in text.unicodeScalars where scalar != "<" && scalar != ">" {
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator, .spaceSeparator: clean.append(" ")
            case .format, .privateUse, .surrogate, .unassigned: continue
            default: clean.append(scalar)
            }
        }
        var words = String(clean).split(separator: " ").joined(separator: " ")
        for (open, close) in [("\"", "\""), ("«", "»"), ("“", "”")] where words.count > 2 && words.hasPrefix(open) && words.hasSuffix(close) {
            words = String(words.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        guard words.count > maxLength else { return words }
        return words.prefix(maxLength - 1).trimmingCharacters(in: .whitespaces) + "…"
    }
}
