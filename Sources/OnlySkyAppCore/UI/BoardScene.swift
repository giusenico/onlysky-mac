// OnlySkyAppCore — how the board moves. A new box is there at once, faint for a moment and a little smaller; the
// others glide to their new places, their arrows with them.
//
// The edits of one answer come faster than a glide ends, so each glide starts from what is on screen at that moment
// (`BoardGlide.scene(at:)`): nothing ever jumps. It starts fast and ends slowly, so a drawing that changes ten times a second
// still keeps up with it.
//
// The drawing is as large as fits, never above its own size and never so small that its words cannot be read: from there on it moves
// under the window to keep the newest box in sight (`BoardCamera`), and the owner can scroll it.
import Combine
import Foundation
import OnlySkyCore
import SwiftUI

// MARK: - What is on screen at one moment

struct BoardScene: Equatable {
    struct Box: Equatable {
        let node: BoardDiagram.Node
        let text: BoardText
        var frame: CGRect
        /// 0: not there yet; 1: all there.
        var presence: Double = 1
    }

    /// An arrow by its bends, or, on its way from one shape to another, by many points along it.
    enum Line: Equatable {
        case route([CGPoint], down: Bool)
        case free([CGPoint])
    }

    struct Arrow: Equatable {
        let id: String
        let from: String
        let to: String
        var line: Line
        var text: BoardText?
        /// The middle of its label.
        var label = CGPoint.zero
        var presence: Double = 1
    }

    var boxes: [Box] = []
    var arrows: [Arrow] = []
    var camera = BoardCamera()

    init() {}

    init(_ display: BoardDisplay, camera: BoardCamera = BoardCamera()) {
        self.camera = camera
        let placement = display.placement
        boxes = display.diagram.nodes.compactMap { node in
            guard let frame = placement.frames[node.id], let text = display.texts[node.id] else { return nil }
            return Box(node: node, text: text, frame: frame)
        }
        arrows = display.diagram.links.compactMap { link in
            guard let route = placement.routes[link.id], route.count > 1 else { return nil }
            let label = placement.labels[link.id].map { CGPoint(x: $0.midX, y: $0.midY) }
            return Arrow(
                id: link.id, from: link.from, to: link.to, line: .route(route, down: display.diagram.layout == .down),
                text: label == nil ? nil : display.texts[link.id], label: label ?? .zero
            )
        }
    }
}

// MARK: - From one to the next

struct BoardGlide {
    static let duration = SkyMotion.glide
    /// A new box is all there before the others have arrived.
    static let fade: TimeInterval = 0.2

    private let start: BoardScene
    private let end: BoardScene
    let target: BoardScene

    init(from: BoardScene, to target: BoardScene) {
        self.target = target
        var (start, end) = (BoardScene(), BoardScene())
        (start.camera, end.camera) = (from.camera, target.camera)
        // A box that is not to be seen yet has no place to glide from: its link came in the same breath.
        let before = Dictionary(from.boxes.filter { $0.presence > 0.02 }.map { ($0.node.id, $0) }, uniquingKeysWith: { $1 })
        let after = Set(target.boxes.map(\.node.id))
        // What is gone fades where it was, under the rest.
        for var box in from.boxes where !after.contains(box.node.id) {
            start.boxes.append(box)
            box.presence = 0
            end.boxes.append(box)
        }
        for box in target.boxes {
            var first = BoardScene.Box(node: box.node, text: box.text, frame: box.frame, presence: 0)
            if let was = before[box.node.id] { (first.frame, first.presence) = (was.frame, was.presence) }
            start.boxes.append(first)
            end.boxes.append(box)
        }

        let arrowsBefore = Dictionary(from.arrows.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let arrowsAfter = Set(target.arrows.map(\.id))
        for var arrow in from.arrows where !arrowsAfter.contains(arrow.id) {
            start.arrows.append(arrow)
            arrow.presence = 0
            end.arrows.append(arrow)
        }
        let places = Dictionary(target.boxes.map { ($0.node.id, $0.frame) }, uniquingKeysWith: { $1 })
        for arrow in target.arrows {
            var (first, last) = (arrow, arrow)
            if let was = arrowsBefore[arrow.id] {
                (first.line, last.line) = Self.matched(was.line, arrow.line)
                (first.label, first.presence) = (was.text == nil ? arrow.label : was.label, was.presence)
            } else {
                // A new arrow holds on to its two boxes, wherever they still are.
                func behind(_ box: String) -> CGVector {
                    guard let was = before[box]?.frame, let place = places[box] else { return .zero }
                    return CGVector(dx: was.midX - place.midX, dy: was.midY - place.midY)
                }
                let (tail, head) = (behind(arrow.from), behind(arrow.to))
                if tail != .zero || head != .zero {
                    let points = Self.samples(arrow.line)
                    last.line = .free(points)
                    first.line = .free(points.enumerated().map { index, point in
                        let part = CGFloat(index) / CGFloat(points.count - 1)
                        return CGPoint(x: point.x + tail.dx * (1 - part) + head.dx * part, y: point.y + tail.dy * (1 - part) + head.dy * part)
                    })
                    first.label = CGPoint(x: arrow.label.x + (tail.dx + head.dx) / 2, y: arrow.label.y + (tail.dy + head.dy) / 2)
                }
                first.presence = 0
            }
            start.arrows.append(first)
            end.arrows.append(last)
        }
        self.start = start
        self.end = end
    }

    func isDone(at time: TimeInterval) -> Bool { time >= Self.duration }

    func scene(at time: TimeInterval) -> BoardScene {
        guard !isDone(at: time) else { return target }
        func eased(_ length: TimeInterval) -> CGFloat {
            let rest = 1 - min(1, max(0, time / length))
            return 1 - rest * rest * rest
        }
        let (part, shown) = (eased(Self.duration), Double(eased(Self.fade)))
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * part }
        func mix(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: mix(a.x, b.x), y: mix(a.y, b.y)) }
        var scene = end
        scene.camera = BoardCamera(scale: mix(start.camera.scale, end.camera.scale), origin: mix(start.camera.origin, end.camera.origin))
        for index in scene.boxes.indices {
            let (a, b) = (start.boxes[index].frame, end.boxes[index].frame)
            scene.boxes[index].frame = CGRect(x: mix(a.minX, b.minX), y: mix(a.minY, b.minY), width: mix(a.width, b.width), height: mix(a.height, b.height))
            scene.boxes[index].presence = start.boxes[index].presence + (end.boxes[index].presence - start.boxes[index].presence) * shown
        }
        for index in scene.arrows.indices {
            let (a, b) = (start.arrows[index], end.arrows[index])
            switch (a.line, b.line) {
            case (.route(let one, _), .route(let other, let down)): scene.arrows[index].line = .route(zip(one, other).map(mix), down: down)
            case (.free(let one), .free(let other)): scene.arrows[index].line = .free(zip(one, other).map(mix))
            default: break
            }
            scene.arrows[index].label = mix(a.label, b.label)
            scene.arrows[index].presence = a.presence + (b.presence - a.presence) * shown
        }
        return scene
    }

    /// The same number of points in both. Bend by bend only between two routes of the same shape: else a corner would snap at the end.
    private static func matched(_ one: BoardScene.Line, _ other: BoardScene.Line) -> (BoardScene.Line, BoardScene.Line) {
        if case .route(let a, let down) = one, case .route(let b, down) = other, a.count == b.count, bends(a, down) == bends(b, down) { return (one, other) }
        return (.free(samples(one)), .free(samples(other)))
    }

    /// Which of its pieces go across.
    private static func bends(_ points: [CGPoint], _ down: Bool) -> [Bool] {
        zip(points, points.dropFirst()).map { down ? abs($0.y - $1.y) < 0.5 : abs($0.x - $1.x) < 0.5 }
    }

    /// `count` points along it, at the same distance from each other.
    static func samples(_ line: BoardScene.Line, count: Int = 49) -> [CGPoint] {
        let points: [CGPoint]
        switch line {
        case .route(let route, let down): points = BoardCurve.samples(route, down: down)
        case .free(let free): points = free
        }
        guard let first = points.first, points.count > 1 else { return [CGPoint](repeating: points.first ?? .zero, count: count) }
        var lengths: [CGFloat] = [0]
        for (a, b) in zip(points, points.dropFirst()) { lengths.append(lengths[lengths.count - 1] + hypot(b.x - a.x, b.y - a.y)) }
        let whole = lengths[lengths.count - 1]
        guard whole > 0 else { return [CGPoint](repeating: first, count: count) }
        var piece = 0
        return (0..<count).map { index in
            let wanted = whole * CGFloat(index) / CGFloat(count - 1)
            while piece + 2 < lengths.count, lengths[piece + 1] < wanted { piece += 1 }
            let length = lengths[piece + 1] - lengths[piece]
            let part = length > 0 ? min(1, (wanted - lengths[piece]) / length) : 0
            return CGPoint(x: points[piece].x + (points[piece + 1].x - points[piece].x) * part, y: points[piece].y + (points[piece + 1].y - points[piece].y) * part)
        }
    }
}

// MARK: - How large, and which part

struct BoardCamera: Equatable {
    /// Around the drawing.
    static let margin: CGFloat = 16
    /// The smallest words on the board are still 9 pt.
    static let leastScale: CGFloat = 9.0 / 12

    var scale: CGFloat = 1
    /// Where the drawing's (0, 0) is in the window.
    var origin = CGPoint.zero

    /// The whole drawing if it fits; else as little moved from `last` as shows `newest`. A drawing that fits starts where it grows from (the
    /// top of a flow that goes down, the left of one that goes right), so that what is there stays put; a map stands in the middle.
    static func on(_ content: CGSize, in window: CGSize, layout: BoardDiagram.Layout, newest: CGRect?, last: BoardCamera?) -> BoardCamera {
        guard content.width > 0, content.height > 0, window.width > 2 * margin, window.height > 2 * margin else { return BoardCamera() }
        let fitting = min((window.width - 2 * margin) / content.width, (window.height - 2 * margin) / content.height)
        let scale = min(1, max(leastScale, fitting))
        func place(_ size: CGFloat, _ room: CGFloat, fromStart: Bool, _ newest: ClosedRange<CGFloat>?, _ last: CGFloat?) -> CGFloat {
            let slack = room - 2 * margin - size * scale
            // Half a point: what fits exactly does not scroll by a rounding.
            guard slack < -0.5 else { return fromStart ? margin : margin + slack / 2 }
            var origin = min(margin, max(margin + slack, last ?? margin))
            if let newest {
                let (low, high) = (newest.lowerBound * scale, newest.upperBound * scale)
                origin = max(origin, margin - low)
                origin = min(origin, room - margin - high)
                origin = max(origin, margin - low)
            }
            return min(margin, max(margin + slack, origin))
        }
        return BoardCamera(scale: scale, origin: CGPoint(
            x: place(content.width, window.width, fromStart: layout == .right, newest.map { $0.minX...$0.maxX }, last?.origin.x),
            y: place(content.height, window.height, fromStart: layout == .down, newest.map { $0.minY...$0.maxY }, last?.origin.y)
        ))
    }

    /// Scrolled by the owner, no further than the drawing goes.
    func moved(by step: CGSize, _ content: CGSize, in window: CGSize) -> BoardCamera {
        func place(_ origin: CGFloat, _ step: CGFloat, _ size: CGFloat, _ room: CGFloat) -> CGFloat {
            let slack = room - 2 * Self.margin - size * scale
            return slack < -0.5 ? min(Self.margin, max(Self.margin + slack, origin + step)) : origin
        }
        return BoardCamera(scale: scale, origin: CGPoint(
            x: place(origin.x, step.width, content.width, window.width), y: place(origin.y, step.height, content.height, window.height)
        ))
    }

    /// How much of the drawing is past each edge of the window.
    func hidden(_ content: CGSize, in window: CGSize) -> EdgeInsets {
        func past(_ length: CGFloat) -> CGFloat { length > 0.5 ? length : 0 }
        return EdgeInsets(
            top: past(-origin.y), leading: past(-origin.x),
            bottom: past(origin.y + content.height * scale - window.height), trailing: past(origin.x + content.width * scale - window.width)
        )
    }
}

// MARK: - The stage

/// Turns each new display into a glide from what is on screen.
@MainActor
public final class BoardStage: ObservableObject {
    /// Something glides: frames are needed. At rest no clock runs.
    @Published private(set) var isMoving = false

    /// The room for the drawing; the view tells it.
    private(set) var room: CGSize
    /// Where the buttons are in the window (from its top left corner); the view tells it.
    var buttons = CGRect.zero

    /// From here on the edges resize the window.
    static let edge: CGFloat = 6

    private let scheduler: Scheduling
    private let reduceMotion: () -> Bool
    private var display: BoardDisplay?
    private var glide = BoardGlide(from: BoardScene(), to: BoardScene())
    private var startedAt = Date.distantPast
    private var endWork: ScheduledWork?
    private var subscription: AnyCancellable?

    public init(model: BoardModel, scheduler: Scheduling, reduceMotion: @escaping () -> Bool, room: CGSize = .zero) {
        self.scheduler = scheduler
        self.reduceMotion = reduceMotion
        self.room = room
        subscription = model.$display.sink { [weak self] display in self?.show(display) }
    }

    func scene(at date: Date) -> BoardScene { glide.scene(at: date.timeIntervalSince(startedAt)) }

    var now: BoardScene { scene(at: scheduler.now) }

    /// How much of the drawing is past each edge of the room.
    var hidden: EdgeInsets {
        display.map { glide.target.camera.hidden($0.placement.size, in: room) } ?? EdgeInsets()
    }

    private func show(_ new: BoardDisplay?) {
        let old = display
        display = new
        guard let new else {
            stand(BoardScene())
            return
        }
        // Stopped, resumed: nothing in the drawing moves.
        if let old, old.placement == new.placement, old.diagram == new.diagram { return }
        let target = BoardScene(new, camera: camera(for: new, newest: new.latest.flatMap { new.placement.frames[$0] }))
        guard !reduceMotion() else {
            stand(target)
            return
        }
        glide = BoardGlide(from: now, to: target)
        startedAt = scheduler.now
        if !isMoving { isMoving = true }
        endWork?.cancel()
        // A frame more than the glide: the last one shows its end.
        endWork = scheduler.schedule(after: BoardGlide.duration + 0.03) { [weak self] in self?.isMoving = false }
    }

    private func camera(for display: BoardDisplay, newest: CGRect?) -> BoardCamera {
        BoardCamera.on(display.placement.size, in: room, layout: display.diagram.layout, newest: newest, last: glide.target.boxes.isEmpty ? nil : glide.target.camera)
    }

    /// The window changed size: the drawing goes with it, without a glide of its own.
    func resize(_ size: CGSize) {
        guard size != room else { return }
        room = size
        guard let display else { return }
        stand(BoardScene(display, camera: camera(for: display, newest: display.latest.flatMap { display.placement.frames[$0] })))
    }

    /// A press here (from the top left corner of a window of this size) moves the window: anywhere but on the buttons and the edges.
    public func dragsWindow(at point: CGPoint, in window: CGSize) -> Bool {
        CGRect(origin: .zero, size: window).insetBy(dx: Self.edge, dy: Self.edge).contains(point) && !buttons.insetBy(dx: -2, dy: -2).contains(point)
    }

    /// The owner scrolls.
    public func scroll(by step: CGSize) {
        guard let display else { return }
        let camera = glide.target.camera.moved(by: step, display.placement.size, in: room)
        guard camera != glide.target.camera else { return }
        stand(BoardScene(display, camera: camera))
    }

    private func stand(_ scene: BoardScene) {
        endWork?.cancel()
        glide = BoardGlide(from: scene, to: scene)
        startedAt = .distantPast
        if isMoving { isMoving = false } else { objectWillChange.send() }
    }
}
