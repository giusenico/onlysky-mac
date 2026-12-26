// OnlySkyModels — pure mapping from computer-use toolset calls to contract actions.
// Member names and inputs verified on https://platform.claude.com/docs/en/agents-and-tools/tool-use/computer-use-tool
// and the `ComputerToolset20260801` entry of the Messages API reference (December 2026).
import CoreGraphics
import Foundation
import OnlySkyContract

public enum ComputerUseMapping {
    /// The pixel space of the screenshot the model is looking at, and how it maps to global screen points.
    public struct Geometry: Equatable, Sendable {
        public var pixelWidth: Int
        public var pixelHeight: Int
        /// Screen points per image pixel (`CapturedFrame.pointsPerPixel`).
        public var pointsPerPixel: Double
        /// Where its top-left corner lies (`CapturedFrame.origin`).
        public var origin: CGPoint

        public init(pixelWidth: Int, pixelHeight: Int, pointsPerPixel: Double, origin: CGPoint = .zero) {
            self.pixelWidth = pixelWidth
            self.pixelHeight = pixelHeight
            self.pointsPerPixel = pointsPerPixel
            self.origin = origin
        }

        public init(frame: CapturedFrame) {
            self.init(pixelWidth: frame.pixelWidth, pixelHeight: frame.pixelHeight, pointsPerPixel: frame.pointsPerPixel, origin: frame.origin)
        }

        /// Where a part of the screenshot lies, in global screen points.
        func area(of region: Region) -> CGRect {
            CGRect(
                x: Double(origin.x) + Double(region.x) * pointsPerPixel, y: Double(origin.y) + Double(region.y) * pointsPerPixel,
                width: Double(region.width) * pointsPerPixel, height: Double(region.height) * pointsPerPixel
            )
        }

        /// Where the whole of it lies.
        var area: CGRect { area(of: Region(x: 0, y: 0, width: pixelWidth, height: pixelHeight)) }
    }

    public struct ScreenPoint: Equatable, Sendable {
        public var x: Int
        public var y: Int

        public init(x: Int, y: Int) {
            self.x = x
            self.y = y
        }
    }

    /// A rectangle of the latest screenshot, in whole pixels: top-left `x`, `y`; `width`, `height` > 0;
    /// inside the screenshot.
    public struct Region: Equatable, Sendable {
        public var x: Int
        public var y: Int
        public var width: Int
        public var height: Int

        public init(x: Int, y: Int, width: Int, height: Int) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    /// What one member call becomes.
    public enum Call: Equatable, Sendable {
        /// Capture a new frame and return it as the result. No action.
        case screenshot
        /// Return a closer look at this region of the latest screenshot (`zoom`). No action: coordinates
        /// stay in the full screenshot's pixels.
        case zoom(Region)
        /// Perform these actions in order; `note` is added to the result text.
        case actions([Action], note: String?)
    }

    /// The 17 members of `computer_toolset_20260801`.
    public static let members = [
        "screenshot", "zoom", "left_click", "right_click", "middle_click", "double_click", "triple_click",
        "left_click_drag", "mouse_move", "left_mouse_down", "left_mouse_up", "cursor_position",
        "scroll", "type", "key", "hold_key", "wait",
    ]

    /// Shortest `left_click_drag`, in screenshot pixels (what the model sees and is told).
    public static let minDragPixels = 10
    /// Shortest `left_click_drag` between the mapped screen points (what the gate measures). Above the
    /// gate's ~8 pt click/drag threshold: whatever the scale, a drag that passes is never a click in
    /// disguise (a 1-pt ⌥-drag is an ⌥-click to AppKit and WebKit).
    public static let minDragPoints = 10

    /// The members offered in guide mode, where the model only looks: everything else is withheld through
    /// `configs` and refused by the batch.
    public static let guideMembers: Set<String> = ["screenshot", "zoom", "wait"]

    /// Members with a contract equivalent, and `zoom`, which is read-only and needs none. The three others
    /// are withheld through `configs` and, if called anyway, answered with "azione non supportata":
    /// `left_mouse_down`/`left_mouse_up` (a run that stops between them leaves the button pressed, and the
    /// gate sees half a gesture: `mouse_path` is the whole of it) and `cursor_position` (only useful with the
    /// two above or clicks at the cursor, both refused).
    public static let enabledMembers: Set<String> = [
        "screenshot", "zoom", "left_click", "right_click", "middle_click", "double_click", "triple_click",
        "left_click_drag", "mouse_move", "type", "key", "hold_key", "scroll", "wait",
    ]

    /// The platform's ActionPerformer caps a wait at 5 s; the mapping clamps to the same value and says so.
    static let maxWaitMilliseconds = 5_000
    static let maxScrollAmount = 30
    static let maxKeyRepeat = 10
    static let maxTypeLength = 2000
    /// Lines of one `type` (a final line break does not start another): each is up to two actions, the text and Return.
    static let maxTypeLines = 30
    /// Largest screen coordinate accepted after scaling, on either side of zero (far beyond any display, far below Int's range).
    static let maxScreenCoordinate: Double = 1_000_000
    /// The only enabled members allowed before the conversation has a screenshot: every other action
    /// (click, key, type, scroll) would be blind input.
    static let membersWithoutScreenshot: Set<String> = ["screenshot", "wait"]

    /// Maps one member call. Throws for unsupported members, invalid input, unknown keys and
    /// coordinates outside the screenshot: no action is produced in those cases.
    public static func call(member: String, input: JSONValue, geometry: Geometry) throws -> Call {
        guard case .object(let fields) = input else { throw ComputerUseMappingError.invalidInput(member) }
        switch member {
        case "screenshot":
            return .screenshot
        case "zoom":
            return try zoom(fields, geometry: geometry)
        case "left_click":
            return try click(member, fields, button: .left, count: 1, geometry: geometry)
        case "right_click":
            return try click(member, fields, button: .right, count: 1, geometry: geometry)
        case "middle_click":
            return try click(member, fields, button: .middle, count: 1, geometry: geometry)
        case "double_click":
            return try click(member, fields, button: .left, count: 2, geometry: geometry)
        case "triple_click":
            return try click(member, fields, button: .left, count: 3, geometry: geometry)
        case "left_click_drag":
            return try drag(fields, geometry: geometry)
        case "mouse_move":
            guard let point = try point(fields["coordinate"], geometry: geometry) else {
                throw ComputerUseMappingError.invalidInput(member)
            }
            return .actions([.movePointer(x: point.x, y: point.y)], note: nil)
        case "type":
            return try type(fields)
        case "key":
            return try key(fields)
        case "hold_key":
            return try holdKey(fields)
        case "scroll":
            return try scroll(fields, geometry: geometry)
        case "wait":
            return try wait(fields)
        default:
            throw ComputerUseMappingError.unsupported(member)
        }
    }

    /// Image pixel → global screen point: `origin + x * pointsPerPixel`, rounded. Refuses points outside the screenshot,
    /// a scale that is not a finite positive number, and a result that is not a finite, plausible screen
    /// coordinate — always before converting to Int, which would trap.
    public static func screenPoint(x: Double, y: Double, in geometry: Geometry) throws -> ScreenPoint {
        let scale = geometry.pointsPerPixel
        guard x.isFinite, y.isFinite, x >= 0, y >= 0,
              x < Double(geometry.pixelWidth), y < Double(geometry.pixelHeight),
              scale.isFinite, scale > 0 else {
            throw ComputerUseMappingError.outOfBounds
        }
        // Rounded, but never past its last point: the next one may be on another display.
        let area = geometry.area
        let pointX = min((Double(area.minX) + x * scale).rounded(), Double(area.maxX).rounded(.up) - 1)
        let pointY = min((Double(area.minY) + y * scale).rounded(), Double(area.maxY).rounded(.up) - 1)
        guard pointX.isFinite, pointY.isFinite, abs(pointX) <= maxScreenCoordinate, abs(pointY) <= maxScreenCoordinate else {
            throw ComputerUseMappingError.outOfBounds
        }
        return ScreenPoint(x: Int(pointX), y: Int(pointY))
    }

    // MARK: - Members

    /// `region: [x0, y0, x1, y1]`, the top-left and bottom-right corners in pixels of the latest screenshot.
    /// The smallest whole-pixel rectangle covering it; refused when inverted, empty or outside the screenshot.
    private static func zoom(_ fields: [String: JSONValue], geometry: Geometry) throws -> Call {
        guard case .array(let corners) = fields["region"], corners.count == 4 else {
            throw ComputerUseMappingError.invalidInput("zoom")
        }
        let values = corners.compactMap(number)
        guard values.count == 4, values.allSatisfy(\.isFinite) else { throw ComputerUseMappingError.invalidInput("zoom") }
        let (x0, y0, x1, y1) = (values[0], values[1], values[2], values[3])
        guard x0 >= 0, y0 >= 0, x1 <= Double(geometry.pixelWidth), y1 <= Double(geometry.pixelHeight) else {
            throw ComputerUseMappingError.outOfBounds
        }
        guard x0 < x1, y0 < y1 else { throw ComputerUseMappingError.invalidInput("zoom") }
        let left = Int(x0.rounded(.down)), top = Int(y0.rounded(.down))
        let right = Int(x1.rounded(.up)), bottom = Int(y1.rounded(.up))
        return .zoom(Region(x: left, y: top, width: right - left, height: bottom - top))
    }

    /// Any click member. Never without a coordinate (no click at wherever the cursor happens to be). A
    /// plain left single click stays `clickPoint`; any other button, count or held modifier is a
    /// `pointerClick`.
    private static func click(
        _ member: String, _ fields: [String: JSONValue], button: MouseButton, count: Int, geometry: Geometry
    ) throws -> Call {
        let modifiers = try modifiers(fields, member: member)
        guard let point = try point(fields["coordinate"], geometry: geometry) else {
            throw ComputerUseMappingError.unsupported(tr("\(member) senza coordinate", "\(member) without coordinates"))
        }
        if button == .left, count == 1, modifiers.isEmpty {
            return .actions([.clickPoint(x: point.x, y: point.y)], note: nil)
        }
        return .actions([.pointerClick(x: point.x, y: point.y, button: button, count: count, modifiers: modifiers)], note: nil)
    }

    /// `left_click_drag`: both points are required and must be inside the screenshot, and at least
    /// `minDragPixels` apart in the screenshot AND `minDragPoints` apart once mapped. The second check is
    /// made on the integer screen points the action carries, the same values the gate measures, so it holds
    /// at any scale (with fewer points than pixels per screenshot pixel, 10 pixels can be under 8 points).
    private static func drag(_ fields: [String: JSONValue], geometry: Geometry) throws -> Call {
        let modifiers = try modifiers(fields, member: "left_click_drag")
        guard let from = pixels(fields["start_coordinate"]), let to = pixels(fields["coordinate"]) else {
            throw ComputerUseMappingError.invalidInput("left_click_drag")
        }
        let start = try screenPoint(x: from.x, y: from.y, in: geometry)
        let end = try screenPoint(x: to.x, y: to.y, in: geometry)
        guard hypot(to.x - from.x, to.y - from.y) >= Double(minDragPixels),
              hypot(Double(end.x - start.x), Double(end.y - start.y)) >= Double(minDragPoints) else {
            throw ComputerUseMappingError.dragTooShort(minPixels: minDragPixels)
        }
        return .actions([.drag(fromX: start.x, fromY: start.y, toX: end.x, toY: end.y, modifiers: modifiers)], note: nil)
    }

    /// An `[x, y]` pair of numbers in screenshot pixels; nil when absent or not such a pair.
    static func pixels(_ value: JSONValue?) -> (x: Double, y: Double)? {
        guard case .array(let pair)? = value, pair.count == 2, let x = number(pair[0]), let y = number(pair[1]) else { return nil }
        return (x, y)
    }

    /// An `[x, y]` pair in screenshot pixels → a screen point; nil when absent or not a pair of numbers;
    /// throws `outOfBounds` outside the screenshot.
    private static func point(_ value: JSONValue?, geometry: Geometry) throws -> ScreenPoint? {
        guard let pair = pixels(value) else { return nil }
        return try screenPoint(x: pair.x, y: pair.y, in: geometry)
    }

    /// The modifiers held for one click, drag, path or scroll (`text`: `shift`, `ctrl`, `alt`, `super`, or a
    /// `+`-joined combination; `super` is cmd, `option` is alt). Absent, null or blank: none. A name that
    /// is not a modifier throws `unknownKey`; a value that is not a string throws `invalidInput`.
    static func modifiers(_ fields: [String: JSONValue], member: String) throws -> Set<Modifier> {
        guard let value = fields["text"], value != .null else { return [] }
        guard case .string(let text) = value else { throw ComputerUseMappingError.invalidInput(member) }
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        var result = Set<Modifier>()
        for part in text.components(separatedBy: "+") {
            guard let modifier = modifier(named: part.trimmingCharacters(in: .whitespaces)) else {
                throw ComputerUseMappingError.unknownKey(text)
            }
            result.insert(modifier)
        }
        return result
    }

    /// Text for the focused field, bounded as a whole. The host never gets a line break or a tab in a text: Return
    /// and Tab are always their own `key` actions, so its gate sees them (a Return may send or submit; a tab then a
    /// space may move focus to a button and press it). Each line break of the text (\r\n is one) becomes that Return,
    /// between the lines it separates; an empty line is only its Return. A tab refuses the whole text.
    private static func type(_ fields: [String: JSONValue]) throws -> Call {
        guard case .string(let text) = fields["text"], !text.isEmpty else {
            throw ComputerUseMappingError.invalidInput("type")
        }
        guard text.count <= maxTypeLength else { throw ComputerUseMappingError.textTooLong(max: maxTypeLength) }
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        // Every kind of line break is looked for again: none may be left inside a line.
        if lines.contains(where: { $0.unicodeScalars.contains { $0.properties.generalCategory == .control || CharacterSet.newlines.contains($0) } }) {
            throw ComputerUseMappingError.textWithControlCharacters
        }
        guard lines.count - (lines.last == "" ? 1 : 0) <= maxTypeLines else { throw ComputerUseMappingError.tooManyLines(max: maxTypeLines) }
        var actions: [Action] = []
        for (index, line) in lines.enumerated() {
            if index > 0 { actions.append(.key(KeyChord(modifiers: [], key: "return"))) }
            if !line.isEmpty { actions.append(.type(element: nil, text: line)) }
        }
        return .actions(actions, note: nil)
    }

    private static func key(_ fields: [String: JSONValue]) throws -> Call {
        guard case .string(let text) = fields["text"] else { throw ComputerUseMappingError.invalidInput("key") }
        let chord = try keyChord(text)
        var count = 1
        if let value = fields["repeat"], value != .null {
            guard let repeatCount = integer(value), repeatCount >= 1 else {
                throw ComputerUseMappingError.invalidInput("key")
            }
            guard repeatCount <= maxKeyRepeat else { throw ComputerUseMappingError.repeatTooLarge(max: maxKeyRepeat) }
            count = repeatCount
        }
        return .actions(Array(repeating: .key(chord), count: count), note: nil)
    }

    /// The key goes down, stays down, comes up: `duration` seconds, the documented 300 cut to what the platform holds. A modifier alone is
    /// no key: it goes in the `text` of what it is held for.
    private static func holdKey(_ fields: [String: JSONValue]) throws -> Call {
        guard case .string(let text) = fields["text"], let seconds = fields["duration"].flatMap(number), seconds > 0 else {
            throw ComputerUseMappingError.invalidInput("hold_key")
        }
        let chord = try keyChord(text)
        let longest = GestureLimits.maxKeyHoldMs
        guard seconds * 1000 <= Double(longest) else {
            return .actions([.holdKey(chord, ms: longest)], note: tr("Tasto tenuto premuto \(longest / 1000) secondi, il massimo.",
                "Key held down for \(longest / 1000) seconds, the most there is."))
        }
        return .actions([.holdKey(chord, ms: max(1, Int((seconds * 1000).rounded())))], note: nil)
    }

    /// With a coordinate: the pointer moves there, then the scroll happens under it, with the modifiers held for that scroll.
    private static func scroll(_ fields: [String: JSONValue], geometry: Geometry) throws -> Call {
        let modifiers = try modifiers(fields, member: "scroll")
        guard case .string(let name) = fields["scroll_direction"], let direction = ScrollDirection(rawValue: name),
              let amount = fields["scroll_amount"].flatMap(integer), amount >= 1 else {
            throw ComputerUseMappingError.invalidInput("scroll")
        }
        var actions: [Action] = []
        if let coordinate = fields["coordinate"], coordinate != .null {
            guard let point = try point(coordinate, geometry: geometry) else { throw ComputerUseMappingError.invalidInput("scroll") }
            actions.append(.movePointer(x: point.x, y: point.y))
        }
        actions.append(.scroll(direction, amount: min(amount, maxScrollAmount), modifiers: modifiers))
        return .actions(actions, note: amount > maxScrollAmount ? tr("Scorrimento limitato a \(maxScrollAmount) scatti.",
            "Scrolling limited to \(maxScrollAmount) notches.") : nil)
    }

    private static func wait(_ fields: [String: JSONValue]) throws -> Call {
        guard let seconds = fields["duration"].flatMap(number), seconds >= 0 else {
            throw ComputerUseMappingError.invalidInput("wait")
        }
        let requested = (seconds * 1000).rounded()
        guard requested <= Double(maxWaitMilliseconds) else {
            return .actions([.wait(ms: maxWaitMilliseconds)], note: tr("Attesa limitata a 5 secondi.", "Wait limited to 5 seconds."))
        }
        return .actions([.wait(ms: Int(requested))], note: nil)
    }

    // MARK: - JSON helpers

    static func number(_ value: JSONValue) -> Double? {
        switch value {
        case .integer(let integer): Double(integer)
        case .number(let number): number
        default: nil
        }
    }

    static func integer(_ value: JSONValue) -> Int? {
        switch value {
        case .integer(let integer): integer
        case .number(let number) where number.rounded() == number && abs(number) < 1e9: Int(number)
        default: nil
        }
    }
}

/// Why a member call produced no action. `message` is the text of the error tool_result.
public enum ComputerUseMappingError: Error, Equatable, Sendable {
    case unsupported(String)
    case unknownKey(String)
    case outOfBounds
    case invalidInput(String)
    /// `type` text longer than `max` characters.
    case textTooLong(max: Int)
    /// `type` text of more than `max` lines.
    case tooManyLines(max: Int)
    /// `type` text containing a tab or another control character: Tab must be its own `key` action.
    case textWithControlCharacters
    /// `key` with a `repeat` above `max`.
    case repeatTooLarge(max: Int)
    /// `left_click_drag` whose ends are closer than `minPixels` screenshot pixels (or than
    /// `ComputerUseMapping.minDragPoints` once mapped): a click, not a drag.
    case dragTooShort(minPixels: Int)
    /// `mouse_path` shorter than that along its way, or one point with no `hold`.
    case pathTooShort(minPixels: Int)
    case tooManyPoints(max: Int)

    public var message: String {
        switch self {
        case .textTooLong(let max):
            tr("Testo troppo lungo (più di \(max) caratteri). Nessuna azione eseguita: dividilo in più azioni type.",
                "Text too long (more than \(max) characters). No action was performed: split it into several type actions.")
        case .tooManyLines(let max):
            tr("Testo con più di \(max) righe. Nessuna azione eseguita: dividilo in più azioni type.",
                "Text with more than \(max) lines. No action was performed: split it into several type actions.")
        case .textWithControlCharacters:
            tr("Il testo contiene un tab o caratteri di controllo non ammessi. Nessuna azione eseguita: per Tab usa "
                    + "l'azione key con Tab, come azione separata.",
                "The text contains a tab or control characters that are not allowed. No action was performed: for Tab use the key action with "
                    + "Tab, as a separate action.")
        case .dragTooShort(let minPixels):
            tr("Trascinamento troppo corto (estremi a meno di \(minPixels) pixel): non è un trascinamento. Nessuna azione "
                    + "eseguita: per cliccare usa left_click (con text per i tasti modificatori); per piccoli spostamenti usa i tasti freccia.",
                "Drag too short (ends less than \(minPixels) pixels apart): it is not a drag. No action was performed: to click use left_click "
                    + "(with text for the modifier keys); for small movements use the arrow keys.")
        case .pathTooShort(let minPixels):
            tr("Percorso troppo corto (meno di \(minPixels) pixel in tutto). Nessuna azione eseguita: per cliccare usa left_click; per premere a "
                    + "lungo dai un solo punto con hold.",
                "Path too short (less than \(minPixels) pixels in all). No action was performed: to click use left_click; to press and hold "
                    + "give one point with hold.")
        case .tooManyPoints(let max):
            tr("Più di \(max) punti in un percorso. Nessuna azione eseguita: usane meno, con smooth per le curve, o dividilo in più mouse_path.",
                "More than \(max) points in a path. No action was performed: use fewer, with smooth for curves, or split it into several mouse_path calls.")
        case .repeatTooLarge(let max):
            tr("repeat può essere al massimo \(max). Nessuna azione eseguita: ripeti l'azione key se serve.",
                "repeat can be at most \(max). No action was performed: repeat the key action if needed.")
        case .unsupported(let what):
            tr("azione non supportata: \(what). Usa left_click, right_click, middle_click, double_click o triple_click con "
                    + "una coordinata, left_click_drag, mouse_path, mouse_move, type, key, hold_key, scroll, wait, zoom o screenshot.",
                "action not supported: \(what). Use left_click, right_click, middle_click, double_click or triple_click with a coordinate, "
                    + "left_click_drag, mouse_path, mouse_move, type, key, hold_key, scroll, wait, zoom or screenshot.")
        case .unknownKey(let text):
            tr("Tasto sconosciuto: \"\(String(text.prefix(40)))\". Nessuna azione eseguita. Usa nomi come Return, Tab, BackSpace, cmd+s.",
                "Unknown key: \"\(String(text.prefix(40)))\". No action was performed. Use names such as Return, Tab, BackSpace, cmd+s.")
        case .outOfBounds:
            tr("Coordinata fuori dallo screenshot. Nessuna azione eseguita: usa i pixel dello screenshot più recente.",
                "Coordinate outside the screenshot. No action was performed: use pixels of the latest screenshot.")
        case .invalidInput(let member):
            tr("Input non valido per \(member). Nessuna azione eseguita.", "Invalid input for \(member). No action was performed.")
        }
    }
}
