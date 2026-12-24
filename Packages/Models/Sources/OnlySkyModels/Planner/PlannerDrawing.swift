// OnlySkyModels — `draw_on_screen`: circles, rectangles, underlines, arrows and labels over the apps, and one card (a
// checklist, a score, short notes). Only a picture for the owner: it changes no app, so it needs no confirmation and
// passes no gate. The host keeps what is up (`ScreenDrawing.changed(by:)`) and takes it away when it has lost its meaning.
//
// Positions are pixels of the latest screenshot, mapped with the clicks' own geometry. The words may echo the screen:
// one line, cleaned and clipped here, shown as plain text.
import CoreGraphics
import Foundation
import OnlySkyContract

/// What is drawn over the apps: marks at their places (screen points of the captured display, origin at its top-left), and one card.
public struct ScreenDrawing: Equatable, Sendable {
    public enum Colour: String, CaseIterable, Sendable { case blue, red, orange, green }

    public enum Shape: Equatable, Sendable {
        /// Around what is inside.
        case circle(CGRect)
        case rectangle(CGRect)
        /// Under it.
        case underline(CGRect)
        case arrow(from: CGPoint, to: CGPoint)
        /// Words centred on a point: one line, 1–`maxLabelLength` characters.
        case label(String, at: CGPoint)
    }

    public struct Mark: Equatable, Sendable {
        public var shape: Shape
        public var colour: Colour

        public init(_ shape: Shape, colour: Colour = .blue) {
            self.shape = shape
            self.colour = colour
        }
    }

    public struct Row: Equatable, Sendable {
        public var text: String
        /// Ticked or still to do; nil: a row without a box.
        public var done: Bool?

        public init(_ text: String, done: Bool? = nil) {
            self.text = text
            self.done = done
        }
    }

    public struct Card: Equatable, Sendable {
        public var title: String
        public var rows: [Row]
        public var colour: Colour

        public init(title: String, rows: [Row] = [], colour: Colour = .blue) {
            self.title = title
            self.rows = rows
            self.colour = colour
        }
    }

    /// The most marks on the screen at once.
    public static let maxMarks = 12
    public static let maxRows = 8
    public static let maxLabelLength = 40
    public static let maxTitleLength = 60
    public static let maxRowLength = 100

    public var marks: [Mark]
    public var card: Card?

    public init(marks: [Mark] = [], card: Card? = nil) {
        self.marks = marks
        self.card = card
    }

    public var isEmpty: Bool { marks.isEmpty && card == nil }

    /// What is drawn, in a few words: for the call's result and for the note of the turns after it. The title is model text.
    public var summary: String {
        var parts: [String] = []
        if !marks.isEmpty { parts.append(marks.count == 1 ? tr("1 segno", "1 mark") : tr("\(marks.count) segni", "\(marks.count) marks")) }
        if let card {
            let rows = card.rows.isEmpty ? "" : card.rows.count == 1 ? tr(" (1 riga)", " (1 row)")
                : tr(" (\(card.rows.count) righe)", " (\(card.rows.count) rows)")
            parts.append(tr("scheda «\(card.title)»\(rows)", "card “\(card.title)”\(rows)"))
        }
        return parts.joined(separator: tr(" e ", " and "))
    }

    /// What is up after `change`; nil when it would be more than `maxMarks` marks (nothing changes then).
    public func changed(by change: ScreenDrawingChange) -> ScreenDrawing? {
        switch change {
        case .clear: return ScreenDrawing()
        case .replace(let drawing): return drawing
        case .add(let drawing):
            guard marks.count + drawing.marks.count <= Self.maxMarks else { return nil }
            return ScreenDrawing(marks: marks + drawing.marks, card: drawing.card ?? card)
        }
    }
}

/// One `draw_on_screen` call.
public enum ScreenDrawingChange: Equatable, Sendable {
    /// What is there stays; a card takes the place of the card there was.
    case add(ScreenDrawing)
    /// In place of everything.
    case replace(ScreenDrawing)
    case clear
}

/// What the host made of it.
public enum ScreenDrawingAnswer: Equatable, Sendable {
    /// What is on the screen now, all of it.
    case shown(ScreenDrawing)
    /// Nothing changed: with these the marks would be more than `ScreenDrawing.maxMarks`; this many are up.
    case tooMany(up: Int)
    /// This host shows no drawings.
    case unavailable
}

// MARK: - The tool

/// Why a `draw_on_screen` call cannot be drawn, as the model reads it.
struct PlannerDrawingError: Error, Equatable {
    let reason: String

    init(_ reason: String) { self.reason = reason }
}

extension PlannerPrompt {
    static let drawToolName = "draw_on_screen"

    /// `draw_on_screen`, offered in both modes.
    static let drawTool: JSONValue = .object([
        "name": .string(drawToolName),
        "description": """
        Draw over the user's screen, on top of every app: circles, rectangles, underlines, arrows and short labels, and one \
        card with a title and up to 8 rows (a checklist, a score, short notes). It changes no app and clicks pass \
        through it. Use it when the user asks to have something marked, compared or kept in view, or when a mark makes your \
        answer about the screen clearer; not to show your own work, and not for a drawing they want inside an app or a \
        document. mode add keeps what is there (a new card takes the place of the old one: send all its rows again to \
        tick one), replace puts this in place of everything, clear takes everything away. Marks go by themselves as soon as \
        the user or you click, type or scroll, or another window comes in front; the card stays. Your screenshots show neither.
        """,
        "input_schema": [
            "type": "object",
            "properties": [
                "mode": ["type": "string", "enum": ["add", "replace", "clear"]],
                "marks": [
                    "type": "array",
                    "maxItems": .integer(ScreenDrawing.maxMarks),
                    "items": [
                        "type": "object",
                        "properties": [
                            "shape": ["type": "string", "enum": ["circle", "rectangle", "underline", "arrow", "label"]],
                            "at": [
                                "type": "array",
                                "items": ["type": "integer"],
                                "minItems": 2,
                                "maxItems": 4,
                                "description": """
                                Pixels of the latest screenshot. circle, rectangle and underline: [x0, y0, x1, y1], the \
                                exact bounds of what is marked. arrow: [x0, y0, x1, y1], from its tail to its tip. label: \
                                [x, y], its centre.
                                """,
                            ],
                            "text": [
                                "type": "string",
                                "maxLength": .integer(ScreenDrawing.maxLabelLength),
                                "description": "A few words in the user's language. Needed for a label; with another shape they are written beside it.",
                            ],
                            "color": drawColours,
                        ],
                        "required": ["shape", "at"],
                    ],
                ],
                "card": [
                    "type": "object",
                    "properties": [
                        "title": ["type": "string", "maxLength": .integer(ScreenDrawing.maxTitleLength)],
                        "rows": [
                            "type": "array",
                            "maxItems": .integer(ScreenDrawing.maxRows),
                            "items": [
                                "type": "object",
                                "properties": [
                                    "text": ["type": "string", "maxLength": .integer(ScreenDrawing.maxRowLength)],
                                    "done": ["type": "boolean", "description": "Optional: true ticked, false still to do. Leave it out for a row without a box."],
                                ],
                                "required": ["text"],
                            ],
                        ],
                        "color": drawColours,
                    ],
                    "required": ["title"],
                ],
            ],
            "required": ["mode"],
        ],
    ])

    private static let drawColours: JSONValue = ["type": "string", "enum": ["blue", "red", "orange", "green"], "description": "Optional: blue when left out."]

    // MARK: Reading a call

    /// Whether the call places something on the screenshot (a card or a clear does not).
    static func drawingHasMarks(_ input: JSONValue?) -> Bool {
        guard let input, input["mode"]?.stringValue != "clear", case .array(let marks)? = input["marks"] else { return false }
        return !marks.isEmpty
    }

    /// The call as a change in screen points. All of it is right or none of it is drawn: the error says what is wrong.
    static func drawingChange(_ input: JSONValue?, geometry: ComputerUseMapping.Geometry?) throws -> ScreenDrawingChange {
        let mode = input?["mode"]?.stringValue
        guard mode == "add" || mode == "replace" || mode == "clear", let input else {
            throw PlannerDrawingError(tr("mode deve essere add, replace o clear",
                "mode must be add, replace or clear"))
        }
        if mode == "clear" { return .clear }
        var drawing = ScreenDrawing()
        let given = try list(input["marks"], named: "marks")
        guard given.count <= ScreenDrawing.maxMarks else {
            throw PlannerDrawingError(tr("\(given.count) segni, al massimo \(ScreenDrawing.maxMarks)",
                "\(given.count) marks, at most \(ScreenDrawing.maxMarks)"))
        }
        for (index, mark) in given.enumerated() {
            do { drawing.marks += try marks(mark, geometry: geometry) } catch let error as PlannerDrawingError {
                throw PlannerDrawingError(tr("segno \(index + 1): \(error.reason)", "mark \(index + 1): \(error.reason)"))
            }
        }
        guard drawing.marks.count <= ScreenDrawing.maxMarks else {
            throw PlannerDrawingError(tr("\(drawing.marks.count) segni contando le scritte accanto, al massimo \(ScreenDrawing.maxMarks)",
                "\(drawing.marks.count) marks counting the words beside them, at most \(ScreenDrawing.maxMarks)"))
        }
        if let card = input["card"], card != .null { drawing.card = try self.card(card) }
        guard !drawing.isEmpty else { throw PlannerDrawingError(tr("servono marks, card o tutti e due", "marks, card or both are needed")) }
        return mode == "add" ? .add(drawing) : .replace(drawing)
    }

    private static func list(_ value: JSONValue?, named name: String) throws -> [JSONValue] {
        switch value {
        case nil, .null?: return []
        case .array(let items)?: return items
        default: throw PlannerDrawingError(tr("\(name) deve essere una lista", "\(name) must be a list"))
        }
    }

    /// One mark, and the label its words make beside it.
    private static func marks(_ input: JSONValue, geometry: ComputerUseMapping.Geometry?) throws -> [ScreenDrawing.Mark] {
        let name = input["shape"]?.stringValue ?? ""
        guard ["circle", "rectangle", "underline", "arrow", "label"].contains(name) else {
            throw PlannerDrawingError(tr("shape deve essere circle, rectangle, underline, arrow o label",
                "shape must be circle, rectangle, underline, arrow or label"))
        }
        let colour = try colour(input["color"])
        let words = words(input["text"], maxLength: ScreenDrawing.maxLabelLength)
        guard let geometry else { throw PlannerDrawingError(tr("manca lo screenshot", "the screenshot is missing")) }
        var at: [Double] = []
        if case .array(let values)? = input["at"] { at = values.compactMap(ComputerUseMapping.number) }
        guard at.count == (name == "label" ? 2 : 4) else {
            throw PlannerDrawingError(name == "label" ? tr("at deve essere [x, y]", "at must be [x, y]")
                : tr("at deve essere [x0, y0, x1, y1]", "at must be [x0, y0, x1, y1]"))
        }
        let first = try place(at[0], at[1], in: geometry)
        if name == "label" {
            guard let words else { throw PlannerDrawingError(tr("manca text", "text is missing")) }
            return [.init(.label(words, at: first), colour: colour)]
        }
        let second = try place(at[2], at[3], in: geometry)
        if name == "arrow" {
            guard hypot(at[2] - at[0], at[3] - at[1]) >= 20 else {
                throw PlannerDrawingError(tr("freccia troppo corta, almeno 20 pixel",
                    "arrow too short, at least 20 pixels"))
            }
            return [.init(.arrow(from: first, to: second), colour: colour)] + (words.map { [.init(.label($0, at: first), colour: colour)] } ?? [])
        }
        let region = CGRect(x: min(first.x, second.x), y: min(first.y, second.y), width: abs(first.x - second.x), height: abs(first.y - second.y))
        guard abs(at[2] - at[0]) >= 8, name == "underline" || abs(at[3] - at[1]) >= 8 else {
            throw PlannerDrawingError(tr("troppo piccolo, almeno 8 pixel per lato", "too small, at least 8 pixels a side"))
        }
        let shape: ScreenDrawing.Shape = name == "circle" ? .circle(region) : name == "rectangle" ? .rectangle(region) : .underline(region)
        guard let words else { return [.init(shape, colour: colour)] }
        // Under the region, or over it when there is no room below.
        let gap: CGFloat = name == "circle" ? 30 : 22
        let below = region.maxY + gap
        let bottom = CGFloat(Double(geometry.pixelHeight) * geometry.pointsPerPixel)
        let label = CGPoint(x: region.midX, y: below + 14 <= bottom ? below : region.minY - gap)
        return [.init(shape, colour: colour), .init(.label(words, at: label), colour: colour)]
    }

    /// A point of the screenshot on the screen, as a click's; its right and bottom edges count as inside.
    private static func place(_ x: Double, _ y: Double, in geometry: ComputerUseMapping.Geometry) throws -> CGPoint {
        let (width, height) = (Double(geometry.pixelWidth), Double(geometry.pixelHeight))
        guard let point = try? ComputerUseMapping.screenPoint(x: x == width ? x - 1 : x, y: y == height ? y - 1 : y, in: geometry) else {
            throw PlannerDrawingError(tr("fuori dallo screenshot (\(geometry.pixelWidth) × \(geometry.pixelHeight) pixel)",
                "outside the screenshot (\(geometry.pixelWidth) × \(geometry.pixelHeight) pixels)"))
        }
        return CGPoint(x: point.x, y: point.y)
    }

    private static func card(_ input: JSONValue) throws -> ScreenDrawing.Card {
        guard let title = words(input["title"], maxLength: ScreenDrawing.maxTitleLength) else {
            throw PlannerDrawingError(tr("manca il title della scheda",
                "the card’s title is missing"))
        }
        let given = try list(input["rows"], named: "rows")
        guard given.count <= ScreenDrawing.maxRows else {
            throw PlannerDrawingError(tr("\(given.count) righe nella scheda, al massimo \(ScreenDrawing.maxRows)",
                "\(given.count) rows in the card, at most \(ScreenDrawing.maxRows)"))
        }
        let rows = try given.enumerated().map { index, row in
            guard let text = words(row["text"], maxLength: ScreenDrawing.maxRowLength) else {
                throw PlannerDrawingError(tr("riga \(index + 1) della scheda: manca text",
                    "row \(index + 1) of the card: text is missing"))
            }
            guard case .bool(let done)? = row["done"] else { return ScreenDrawing.Row(text) }
            return ScreenDrawing.Row(text, done: done)
        }
        do { return ScreenDrawing.Card(title: title, rows: rows, colour: try colour(input["color"])) } catch let error as PlannerDrawingError {
            throw PlannerDrawingError(tr("scheda: \(error.reason)", "card: \(error.reason)"))
        }
    }

    private static func colour(_ value: JSONValue?) throws -> ScreenDrawing.Colour {
        guard let value, value != .null else { return .blue }
        guard let colour = value.stringValue.flatMap(ScreenDrawing.Colour.init(rawValue:)) else {
            throw PlannerDrawingError(tr("color deve essere blue, red, orange o green", "color must be blue, red, orange or green"))
        }
        return colour
    }

    /// Words for the screen: one line, format characters removed, clipped; nil when nothing is left.
    private static func words(_ value: JSONValue?, maxLength: Int) -> String? {
        value?.stringValue.flatMap { PlannerBatch.cleanedModelText($0, maxLength: .max) }.map { ScreenText.truncate($0, maxLength: maxLength) }
    }
}

extension PlannerMessages {
    static func invalidDrawing(_ reason: String) -> String {
        tr("Disegno non valido: \(reason). Nulla è cambiato sullo schermo.", "Invalid drawing: \(reason). Nothing has changed on the screen.")
    }

    static func drawn(_ drawing: ScreenDrawing) -> String {
        drawing.isEmpty ? tr("Tolto tutto: sullo schermo non c'è più nulla di disegnato.",
            "Everything is cleared: nothing is drawn on the screen any more.")
            : tr("Disegnato. Sullo schermo ora: \(drawing.summary). I tuoi screenshot non li mostrano.",
                "Drawn. On the screen now: \(drawing.summary). Your screenshots do not show it.")
    }

    static func tooManyMarks(up: Int) -> String {
        tr("Troppi segni: sullo schermo ce ne sono già \(up), al massimo \(ScreenDrawing.maxMarks) in tutto. Nulla è cambiato: usa mode "
                + "replace, o meno segni.",
            "Too many marks: there are already \(up) on the screen, at most \(ScreenDrawing.maxMarks) in all. Nothing has changed: use mode "
                + "replace, or fewer marks.")
    }
}
