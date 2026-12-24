// OnlySkyAppCore — what OnlySky has drawn over the apps, as its windows show it. Kit says what is up, whole, every time it changes
// (`SessionEvent.drawings`) and when it goes; here it only gets its places (`DrawingGeometry`).
//
// As an `OverlayClearance` member: a mark on a point Kit is about to hit-test goes, and the card moves to another corner, or goes until
// the turn is over when it has none. The same for the approval panel (`approvalShown`), which nothing drawn may cover.
import Combine
import CoreGraphics
import Foundation
import OnlySkyKit
import OnlySkyModels

public struct DrawingsDisplay: Equatable, Sendable {
    public var marks: [DrawnMark] = []
    public var card: DrawnCard?

    public init(marks: [DrawnMark] = [], card: DrawnCard? = nil) {
        self.marks = marks
        self.card = card
    }
}

@MainActor
public final class DrawingsModel: ObservableObject, HitTestClearing {
    @Published public private(set) var display = DrawingsDisplay()
    /// The one with the keyboard first.
    public var screens: () -> [DrawingScreen] = { [] }

    private let labelSize: (String) -> CGSize
    private let cardSize: (ScreenDrawing.Card) -> CGSize
    private var card: ScreenDrawing.Card?
    private var corner: DrawingCorner?
    /// What the card must be off until the turn is over: the last points hit-tested under it, the approval panel.
    private var boxes: [CGRect] = []
    private var guidanceFrames: [CGRect] = []
    private var watch: AnyCancellable?

    public init(
        labelSize: @escaping (String) -> CGSize = { DrawnLabelLayout.size(for: $0) },
        cardSize: @escaping (ScreenDrawing.Card) -> CGSize = { DrawnCardLayout.size(for: $0) }
    ) {
        self.labelSize = labelSize
        self.cardSize = cardSize
    }

    public func apply(_ event: SessionEvent) {
        switch event {
        case .drawings(let scene):
            card = scene.card.map(Self.plain)
            if card == nil { corner = nil }
            show(DrawingGeometry.marks(scene.marks, labelSize: labelSize, screens: screens()))
        case .finished, .state(.idle):
            boxes = []
            if card != nil, display.card == nil { show(display.marks) }
        default:
            break
        }
    }

    /// The session was rebuilt: the new one has drawn nothing.
    public func reset() {
        (card, corner, boxes) = (nil, nil, [])
        show([])
    }

    public func clear(boxes: [CGRect]) {
        let marks = display.marks.filter { !OverlayClearance.mustOrderOut(windowFrame: $0.frame, boxes: boxes) }
        if let up = display.card, OverlayClearance.mustOrderOut(windowFrame: up.frame, boxes: boxes) {
            self.boxes = boxes
        } else if marks.count == display.marks.count {
            return
        }
        show(marks)
    }

    /// The approval panel has just come up (top-left screen points): off it, in the same turn of the main actor.
    public func approvalShown(frame: CGRect) { clear(boxes: [frame]) }

    /// Keeps the card off `guidance`'s mark.
    public func follow(_ guidance: GuidanceModel) {
        // `@Published` sends the new value before it is stored: use it, never `guidance.mark`.
        watch = guidance.$mark.sink { [weak self] mark in
            guard let self else { return }
            guidanceFrames = mark.map(BarModel.frames(of:)) ?? []
            show(display.marks)
        }
    }

    private func show(_ marks: [DrawnMark]) {
        let next = DrawingsDisplay(marks: marks, card: card.flatMap { placed($0, marks: marks) })
        if next != display { display = next }
    }

    /// On the screen of the first mark, else where the card is, else where the owner writes.
    private func placed(_ card: ScreenDrawing.Card, marks: [DrawnMark]) -> DrawnCard? {
        let screens = screens()
        let anchor = marks.first?.frame ?? display.card?.frame
        let index = anchor.flatMap { GuidanceGeometry.screenIndex(for: CGPoint(x: $0.midX, y: $0.midY), in: screens.map(\.frame)) } ?? 0
        guard screens.indices.contains(index), let place = DrawingGeometry.card(
            size: cardSize(card), screen: screens[index], current: corner, off: boxes, sparing: marks.map(\.frame) + guidanceFrames
        ) else { return nil }
        corner = place.corner
        return DrawnCard(card: card, frame: place.frame)
    }

    /// Model text that may echo the screen: plain lines.
    private static func plain(_ card: ScreenDrawing.Card) -> ScreenDrawing.Card {
        var card = card
        card.title = GuidanceText.flatten(card.title, maxLength: ScreenDrawing.maxTitleLength)
        for index in card.rows.indices { card.rows[index].text = GuidanceText.flatten(card.rows[index].text, maxLength: ScreenDrawing.maxRowLength) }
        return card
    }
}
