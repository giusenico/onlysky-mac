// OnlySkyAppCore — where the bar goes: off the owner's work (second part), and while Guida's mark is up, by a rule of its own. The mark (the point's 44 pt square,
// OnlySky's cursor beside it, the note bubble) is what the owner must see and click, and «Tocca a te» stays
// up until the step is done, so the bar never comes within 12 pt of it. One rule: the bar keeps its
// bottom-centre place when that is clear; otherwise it goes to the top of its screen, below the menu bar
// (centre, then the side away from the point, then the other side), so the mark's whole band stays free:
// Kit gives a point, not the control's extent, and a message field or a toolbar runs sideways. Only when the
// top row is taken too does it go along the bottom row (the side away from the point, then the other); with
// nothing clear it is off screen while the mark is up. The window goes at once and fades in at its new place
// (Reduce Motion: it just appears), so it never sweeps across the control; it comes back the same way when
// the mark goes. (The bar is click-through anyway.) With several displays the bar goes where the owner is
// asked to look: on the mark's screen while a mark is up, by the same rule, then back on its usual one. With no mark, on the
// screen where OnlySky last acted in this turn.
import CoreGraphics
import Foundation

/// A place for the bar on its screen.
public enum BarSlot: String, CaseIterable, Equatable, Sendable {
    case bottomCentre, bottomLeading, bottomTrailing
    case topCentre, topLeading, topTrailing
}

public struct BarPlacement: Equatable, Sendable {
    /// AppKit coordinates (bottom-left origin).
    public let frame: CGRect
    public let slot: BarSlot

    public init(frame: CGRect, slot: BarSlot) {
        self.frame = frame
        self.slot = slot
    }
}

extension BarGeometry {
    /// The top row's distance below the top of the visible frame (the menu bar).
    public static let topMargin: CGFloat = 24
    /// The side places' distance from the visible frame's sides.
    public static let sideMargin: CGFloat = 24

    /// The room there is for the bar on a screen, between the rows' and the sides' margins.
    public static func room(in visibleFrame: CGRect) -> CGSize {
        CGSize(width: max(minWidth, visibleFrame.width - 2 * sideMargin), height: max(0, visibleFrame.height - bottomMargin - topMargin))
    }

    /// The size the owner chose or, when what there is to say is higher than the screen at that size, the largest one at which it is not.
    /// `measure`: the bar's size at a size of its text.
    public static func fitting(_ chosen: BarTextSize, in room: CGSize, measure: (BarTextSize) -> CGSize) -> (size: BarTextSize, bar: CGSize) {
        var (size, bar) = (chosen, measure(chosen))
        for smaller in BarTextSize.allCases.reversed() where smaller.scale < chosen.scale {
            if bar.height <= room.height { break }
            (size, bar) = (smaller, measure(smaller))
        }
        return (size, bar)
    }

    /// The screen the bar is on (index into `screens`, AppKit frames): while Guida's mark is up, the mark's own
    /// (the one holding its point, else the nearest: `GuidanceGeometry`), whatever screen the bar was on; else the one
    /// holding `recent`, what OnlySky last acted on (top-left points); else `usual`. `avoid` as in `placement`: the
    /// point's square first. nil when there is none.
    public static func screenIndex(
        usual: Int?, avoid: [CGRect], recent: CGRect? = nil, screens: [CGRect], mainScreenHeight: CGFloat
    ) -> Int? {
        let topLeft = screens.map { ScreenGeometry.topLeftRect(fromAppKit: $0, mainScreenHeight: mainScreenHeight) }
        if let square = avoid.first(where: OverlayGeometry.isUsable) {
            return GuidanceGeometry.screenIndex(for: CGPoint(x: square.midX, y: square.midY), in: topLeft)
        }
        if let recent, OverlayGeometry.isUsable(recent),
           let index = topLeft.firstIndex(where: { $0.contains(CGPoint(x: recent.midX, y: recent.midY)) }) { return index }
        return usual.flatMap { screens.indices.contains($0) ? $0 : nil }
    }

    /// Where the bar of `size` goes on the screen with `visibleFrame` (AppKit), keeping `keepOutMargin`
    /// from every frame in `avoid` (top-left screen points; the point's square first, as
    /// `BarModel.frames(of:)` gives them); nil when no place on this screen is clear. Off the `boards` too (OnlySky's own
    /// windows, as in the other `placement`) if there is such a place.
    public static func placement(
        size: CGSize, visibleFrame: CGRect, avoid: [CGRect], boards: [CGRect] = [], look: BarLook = BarLook(), mainScreenHeight: CGFloat
    ) -> BarPlacement? {
        if !boards.isEmpty, let placement = placement(
            size: size, visibleFrame: visibleFrame, avoid: avoid + boards, look: look, mainScreenHeight: mainScreenHeight
        ) { return placement }
        let home = frame(size: size, visibleFrame: visibleFrame)
        let zones = avoid.filter(OverlayGeometry.isUsable).map {
            ScreenGeometry.appKitRect(fromTopLeft: $0, mainScreenHeight: mainScreenHeight)
        }
        func isClear(_ candidate: CGRect) -> Bool {
            !zones.contains { OverlayGeometry.overlaps(candidate, $0, margin: keepOutMargin) }
        }
        if let chosen = slots(size: size, visibleFrame: visibleFrame).first(where: { $0.slot == look.place }), isClear(chosen.frame) { return chosen }
        if isClear(home) { return BarPlacement(frame: home, slot: .bottomCentre) }
        let leading = visibleFrame.minX + sideMargin
        let trailing = visibleFrame.maxX - sideMargin - size.width
        let pointIsLeft = zones[0].midX < visibleFrame.midX
        let sides: [(x: CGFloat, top: BarSlot, bottom: BarSlot)] = pointIsLeft
            ? [(trailing, .topTrailing, .bottomTrailing), (leading, .topLeading, .bottomLeading)]
            : [(leading, .topLeading, .bottomLeading), (trailing, .topTrailing, .bottomTrailing)]
        let top = visibleFrame.maxY - topMargin - size.height
        let places: [(CGPoint, BarSlot)] = [(CGPoint(x: home.minX, y: top), .topCentre)]
            + sides.map { (CGPoint(x: $0.x, y: top), $0.top) }
            + sides.map { (CGPoint(x: $0.x, y: home.minY), $0.bottom) }
        for (origin, slot) in places {
            let candidate = CGRect(origin: origin, size: size)
            if isClear(candidate) { return BarPlacement(frame: candidate, slot: slot) }
        }
        return nil
    }
}

// MARK: - Off the work

/// Where the work is on the screen, in top-left screen points: frames only.
public struct BarWork: Equatable, Sendable {
    /// What has the keyboard.
    public var focus: CGRect?
    /// Everything else in the window in front.
    public var items: [CGRect]
    /// What OnlySky last acted on in this turn.
    public var recent: CGRect?

    public init(focus: CGRect? = nil, items: [CGRect] = [], recent: CGRect? = nil) {
        self.focus = focus
        self.items = items
        self.recent = recent
    }
}

/// With no mark up, the bar goes to the one of its six places where it hides least: never on the field being written in
/// or on what OnlySky has just acted on when there is another, then on as few texts and buttons as possible, its usual
/// place when they are equal. Once up it stays where it is unless it is in the way there, or another place is clearly
/// better: a bar that jumps about is worse than one that hides a corner. The place the owner chose (`BarLook`) comes before all that: there,
/// whatever texts are under it, unless it is on what must stay in sight; then as near to it as can be, and back when that is over.
extension BarGeometry {
    /// The bar is judged at least this big: a reply grows while it is read.
    static let roomToGrow = CGSize(width: 420, height: 96)
    /// Another place must hide this much less to leave the present one.
    static let reasonToMove = 0.6
    /// The cost of hiding the field being written in, and what was last acted on: more than anything else can add up to.
    static let hidesFocus = 20.0
    static let hidesRecent = 8.0
    /// The cost of hiding only texts, buttons and fields; of a group of them; of a whole page or window.
    static let hidesItem = 3.0
    static let hidesGroup = 1.0
    static let hidesPage = 0.2

    /// The parts of the screen an area may cover and still be one thing (a field, a button, a line), or a group.
    static let largestThing: CGFloat = 0.06
    static let largestGroup: CGFloat = 0.25

    /// nil when every place comes within `keepOutMargin` of a `keepOut` frame. `boards`: OnlySky's own windows the owner is
    /// looking at (top-left points too). `current`: where the bar is now, while it is up.
    public static func placement(
        size: CGSize, visibleFrame: CGRect, work: BarWork, keepOut: [CGRect], boards: [CGRect] = [], current: BarSlot?,
        look: BarLook = BarLook(), mainScreenHeight: CGFloat
    ) -> BarPlacement? {
        func appKit(_ frame: CGRect) -> CGRect { ScreenGeometry.appKitRect(fromTopLeft: frame, mainScreenHeight: mainScreenHeight) }
        let zones = keepOut.filter(OverlayGeometry.isUsable).map(appKit)
        let screenArea = max(1, visibleFrame.width * visibleFrame.height)
        func share(_ frame: CGRect) -> CGFloat { frame.width * frame.height / screenArea }
        let near = visibleFrame.insetBy(dx: -1, dy: -1)
        var weighed = work.items.filter(OverlayGeometry.isUsable).map(appKit).filter(near.intersects).map { frame -> (CGRect, Double) in
            (frame, share(frame) <= largestThing ? hidesItem : share(frame) <= largestGroup ? hidesGroup : hidesPage)
        }
        var untouchable = boards.filter(OverlayGeometry.isUsable).map { (appKit($0), hidesRecent) }
        for (frame, cost) in [(work.focus, hidesFocus), (work.recent, hidesRecent)] {
            guard let frame = frame.flatMap({ OverlayGeometry.isUsable($0) ? appKit($0) : nil }) else { continue }
            // A page that is written in cannot be kept clear: it counts like any other.
            if share(frame) <= largestGroup { untouchable.append((frame, cost)) } else { weighed.append((frame, hidesPage)) }
        }

        let clear = slots(size: size, visibleFrame: visibleFrame).filter { place in
            !zones.contains { OverlayGeometry.overlaps(place.frame, $0, margin: keepOutMargin) }
        }
        let wanted = clear.filter { $0.slot != look.avoided }
        let places = wanted.isEmpty ? clear : wanted
        let judged = places.map { place -> (place: BarPlacement, hard: Double, cost: Double) in
            let room = grown(place, in: visibleFrame)
            let hard = untouchable.filter { OverlayGeometry.overlaps(room, $0.0, margin: keepOutMargin) }.reduce(0) { $0 + $1.1 }
            return (place, hard, hard + hiding(room, weighed) + reluctance(place.slot, chosen: look.place))
        }
        if let chosen = judged.first(where: { $0.place.slot == look.place }), chosen.hard == 0 { return chosen.place }
        guard let best = judged.min(by: { $0.cost < $1.cost }) else { return nil }
        if let here = judged.first(where: { $0.place.slot == current }), here.cost - best.cost < reasonToMove { return here.place }
        return best.place
    }

    /// The six places, the usual one first.
    private static func slots(size: CGSize, visibleFrame: CGRect) -> [BarPlacement] {
        let home = frame(size: size, visibleFrame: visibleFrame)
        let top = visibleFrame.maxY - topMargin - size.height
        let leading = visibleFrame.minX + sideMargin
        let trailing = visibleFrame.maxX - sideMargin - size.width
        let places: [(CGFloat, CGFloat, BarSlot)] = [
            (home.minX, home.minY, .bottomCentre), (trailing, home.minY, .bottomTrailing), (leading, home.minY, .bottomLeading),
            (home.minX, top, .topCentre), (trailing, top, .topTrailing), (leading, top, .topLeading),
        ]
        return places.map { BarPlacement(frame: CGRect(origin: CGPoint(x: $0.0, y: $0.1), size: size), slot: $0.2) }
    }

    /// Between places that hide the same: the nearest to the one chosen; with none, the usual one, then beside it, then the top.
    private static func reluctance(_ slot: BarSlot, chosen: BarSlot?) -> Double {
        if let chosen {
            func column(_ slot: BarSlot) -> Int { slot.side == .left ? 0 : slot.side == .centre ? 1 : 2 }
            return 0.1 * Double(abs(column(slot) - column(chosen))) + (slot.row == chosen.row ? 0 : 0.25)
        }
        return switch slot {
        case .bottomCentre: 0
        case .bottomTrailing, .bottomLeading: 0.1
        case .topCentre: 0.2
        case .topTrailing, .topLeading: 0.25
        }
    }

    /// The place with room for a longer text: away from its edge of the screen.
    private static func grown(_ place: BarPlacement, in visibleFrame: CGRect) -> CGRect {
        let frame = place.frame
        let width = max(frame.width, roomToGrow.width)
        let height = max(frame.height, roomToGrow.height)
        let x: CGFloat = switch place.slot {
        case .bottomCentre, .topCentre: frame.midX - width / 2
        case .bottomLeading, .topLeading: frame.minX
        case .bottomTrailing, .topTrailing: frame.maxX - width
        }
        let y: CGFloat = switch place.slot {
        case .bottomCentre, .bottomLeading, .bottomTrailing: frame.minY
        case .topCentre, .topLeading, .topTrailing: frame.maxY - height
        }
        return CGRect(x: x, y: y, width: width, height: height).intersection(visibleFrame)
    }

    /// The mean cost of what lies under `area`: at each of its points, the dearest thing there.
    private static func hiding(_ area: CGRect, _ weighed: [(CGRect, Double)]) -> Double {
        let under = weighed.filter { $0.0.intersects(area) }
        guard !under.isEmpty else { return 0 }
        let columns = 14, rows = 5
        var sum = 0.0
        for column in 0..<columns {
            for row in 0..<rows {
                let point = CGPoint(
                    x: area.minX + area.width * (CGFloat(column) + 0.5) / CGFloat(columns),
                    y: area.minY + area.height * (CGFloat(row) + 0.5) / CGFloat(rows)
                )
                sum += under.reduce(0) { $1.0.contains(point) ? max($0, $1.1) : $0 }
            }
        }
        return sum / Double(columns * rows)
    }
}
