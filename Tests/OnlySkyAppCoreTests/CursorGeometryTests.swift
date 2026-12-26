// OnlySky's cursor never covers the point the platform hit-tests: at rest its window sits just beyond a corner
// of the action's keep-out box (the target frame grown a little, or the 44 pt square of a bare point), and it
// glides only along a straight path on which no frame of the window touches any keep-out box.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyAppCore

/// A small deterministic generator (SplitMix64), so random cases are the same on every run.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

extension CGRect {
    var centre: CGPoint { CGPoint(x: midX, y: midY) }
}

@Suite("Cursor geometry: keep-out boxes")
struct CursorKeepOutTests {
    @Test("An element's frame grown by 2 pt; a bare point is a 44 pt square on it (or Kit's frame if larger)")
    func boxes() {
        let frame = CGRect(x: 100, y: 200, width: 80, height: 24)
        #expect(CursorGeometry.keepOut(for: .press(4), frame: frame) == [frame.insetBy(dx: -2, dy: -2)])
        #expect(CursorGeometry.keepOut(for: .clickElement(4), frame: frame) == [frame.insetBy(dx: -2, dy: -2)])
        #expect(CursorGeometry.keepOut(for: .type(element: 2, text: "x"), frame: frame) == [frame.insetBy(dx: -2, dy: -2)])
        let kitPoint = CGRect(x: 628, y: 348, width: 24, height: 24)
        #expect(CursorGeometry.keepOut(for: .clickPoint(x: 640, y: 360), frame: kitPoint) == [CGRect(x: 618, y: 338, width: 44, height: 44)])
        #expect(CursorGeometry.keepOut(for: .clickPoint(x: 640, y: 360), frame: nil) == [CGRect(x: 618, y: 338, width: 44, height: 44)])
        let big = CGRect(x: 600, y: 320, width: 100, height: 100)
        #expect(CursorGeometry.keepOut(for: .clickPoint(x: 640, y: 360), frame: big) == [big.union(CGRect(x: 618, y: 338, width: 44, height: 44))])
        #expect(CursorGeometry.keepOut(points: [CGPoint(x: 10, y: 10), CGPoint(x: 100, y: 50)])
            == [CGRect(x: -12, y: -12, width: 44, height: 44), CGRect(x: 78, y: 28, width: 44, height: 44)])
        #expect(CursorGeometry.unknownPointSide == 44)
    }

    @Test("No frame, or an unusable one, for an action not at a point: nothing to keep out")
    func none() {
        #expect(CursorGeometry.keepOut(for: .press(4), frame: nil).isEmpty)
        #expect(CursorGeometry.keepOut(for: .key(KeyChord(modifiers: [.cmd], key: "s")), frame: nil).isEmpty)
        #expect(CursorGeometry.keepOut(for: .press(4), frame: CGRect(x: 0, y: 0, width: 0, height: 10)).isEmpty)
        #expect(CursorGeometry.keepOut(for: .press(4), frame: CGRect(x: CGFloat.nan, y: 0, width: 10, height: 10)).isEmpty)
    }
}

@Suite("Cursor geometry: at rest")
struct CursorRestTests {
    static let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    @Test("The tip sits just beyond the box's bottom-right corner; the window starts beyond the box")
    func bottomRight() throws {
        let box = CGRect(x: 100, y: 200, width: 80, height: 24)
        let rest = try #require(CursorGeometry.resting(keepOut: [box], screens: [Self.screen]))
        #expect(rest.corner == .bottomRight)
        #expect(rest.frame.origin == CGPoint(x: box.maxX + CursorGeometry.gap, y: box.maxY + CursorGeometry.gap))
        #expect(rest.frame.size == CursorGeometry.windowSize)
        let tip = CursorGeometry.tip(of: rest)
        #expect(tip.x > box.maxX && tip.y > box.maxY)
        #expect(tip.x - box.maxX <= 4 && tip.y - box.maxY <= 4)
        #expect(!rest.frame.intersects(box))
    }

    @Test("At a screen edge it takes another corner, the arrow mirrored to point at the box")
    func edges() throws {
        let rightEdge = CGRect(x: 1400, y: 200, width: 38, height: 24)
        let atRight = try #require(CursorGeometry.resting(keepOut: [rightEdge], screens: [Self.screen]))
        #expect(atRight.corner == .bottomLeft)
        #expect(atRight.frame.maxX == rightEdge.minX - CursorGeometry.gap)
        let bottomRight = CGRect(x: 1400, y: 870, width: 38, height: 28)
        let corner = try #require(CursorGeometry.resting(keepOut: [bottomRight], screens: [Self.screen]))
        #expect(corner.corner == .topLeft)
        #expect(corner.frame.maxY == bottomRight.minY - CursorGeometry.gap)
        let bottom = CGRect(x: 600, y: 880, width: 60, height: 18)
        #expect(try #require(CursorGeometry.resting(keepOut: [bottom], screens: [Self.screen])).corner == .topRight)
        let tips = [atRight, corner].map { CursorGeometry.tip(of: $0) }
        #expect(tips[0].x < rightEdge.minX && tips[0].y > rightEdge.maxY)
        #expect(tips[1].x < bottomRight.minX && tips[1].y < bottomRight.minY)
    }

    @Test("Several boxes (a drag's two points): rests by the last one and touches none")
    func severalBoxes() throws {
        let boxes = CursorGeometry.keepOut(points: [CGPoint(x: 300, y: 300), CGPoint(x: 360, y: 360)])
        let rest = try #require(CursorGeometry.resting(keepOut: boxes, screens: [Self.screen]))
        #expect(boxes.allSatisfy { !rest.frame.intersects($0) })
        // Another box over the last one's bottom-right spot: another corner.
        let blocked = [CGRect(x: 384, y: 384, width: 40, height: 40)] + boxes
        let other = try #require(CursorGeometry.resting(keepOut: blocked, screens: [Self.screen]))
        #expect(other.corner != .bottomRight)
        #expect(blocked.allSatisfy { !other.frame.intersects($0) })
        #expect(CursorGeometry.resting(keepOut: [], screens: [Self.screen]) == nil)
    }

    @Test("Coming from somewhere: the first corner (bottom-right first) whose straight path is clear, so it can glide")
    func fromStart() throws {
        let target = CGRect(x: 900, y: 600, width: 60, height: 24)
        let boxes = CursorGeometry.keepOut(for: .press(1), frame: target)
        let plain = try #require(CursorGeometry.resting(keepOut: boxes, screens: [Self.screen]))
        // From below-right: bottom-right is on the way.
        let below = CGRect(origin: CGPoint(x: 1200, y: 800), size: CursorGeometry.windowSize)
        #expect(CursorGeometry.resting(keepOut: boxes, screens: [Self.screen], from: below) == plain)
        // From above-left: bottom-right would cross the target; another corner whose path is clear.
        let above = CGRect(origin: CGPoint(x: 284, y: 328), size: CursorGeometry.windowSize)
        #expect(!CursorGeometry.pathIsClear(from: above, to: plain.frame, keepOut: boxes))
        let chosen = try #require(CursorGeometry.resting(keepOut: boxes, screens: [Self.screen], from: above))
        #expect(chosen.corner != .bottomRight)
        #expect(CursorGeometry.pathIsClear(from: above, to: chosen.frame, keepOut: boxes))
        #expect(!chosen.frame.intersects(boxes[0]))
        // From on top of the new target: no path is clear; the plain spot (the cursor moves there at once).
        let onTop = CGRect(origin: CGPoint(x: 910, y: 600), size: CursorGeometry.windowSize)
        #expect(CursorGeometry.resting(keepOut: boxes, screens: [Self.screen], from: onTop) == plain)
    }

    @Test("Random targets on random screens: the window never touches the box, never contains the hit point")
    func randomRests() throws {
        var random = SeededRandom(seed: 7)
        let screens = [Self.screen, CGRect(x: 1440, y: -200, width: 1920, height: 1080)]
        for _ in 0..<2000 {
            let screen = screens[Int.random(in: 0...1, using: &random)]
            let width = CGFloat.random(in: 2...400, using: &random)
            let height = CGFloat.random(in: 2...300, using: &random)
            let frame = CGRect(
                x: CGFloat.random(in: screen.minX...(screen.maxX - width), using: &random),
                y: CGFloat.random(in: screen.minY...(screen.maxY - height), using: &random), width: width, height: height
            )
            let action: Action = Bool.random(using: &random) ? .press(1) : .clickPoint(x: Int(frame.midX), y: Int(frame.midY))
            let boxes = CursorGeometry.keepOut(for: action, frame: frame)
            let rest = try #require(CursorGeometry.resting(keepOut: boxes, screens: screens))
            for box in boxes {
                #expect(!rest.frame.intersects(box))
                #expect(!rest.frame.contains(box.centre))
            }
            #expect(!rest.frame.contains(frame.centre))
        }
    }
}

@Suite("Cursor geometry: the glide")
struct CursorGlideTests {
    static let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    @Test("A clear straight path is allowed; one that crosses the box, or starts on it, is not")
    func clearOrNot() throws {
        let size = CursorGeometry.windowSize
        let box = CGRect(x: 600, y: 400, width: 80, height: 24)
        let end = try #require(CursorGeometry.resting(keepOut: [box], screens: [Self.screen])).frame
        let fromBelow = CGRect(origin: CGPoint(x: end.minX + 200, y: end.minY + 150), size: size)
        #expect(CursorGeometry.pathIsClear(from: fromBelow, to: end, keepOut: [box]))
        let fromAbove = CGRect(origin: CGPoint(x: box.minX - 100, y: box.minY - 200), size: size)
        #expect(!CursorGeometry.pathIsClear(from: fromAbove, to: end, keepOut: [box]))
        let onTop = CGRect(origin: CGPoint(x: box.midX, y: box.midY), size: size)
        #expect(!CursorGeometry.pathIsClear(from: onTop, to: end, keepOut: [box]))
        #expect(CursorGeometry.pathIsClear(from: end, to: end, keepOut: [box]))
        // Grazing a corner within half a point counts as crossing.
        let grazing = CGRect(origin: CGPoint(x: box.maxX + 0.2, y: box.minY - 300), size: size)
        let grazingEnd = CGRect(origin: CGPoint(x: box.maxX + 0.2, y: box.maxY + 300), size: size)
        #expect(!CursorGeometry.pathIsClear(from: grazing, to: grazingEnd, keepOut: [box]))
    }

    @Test("Eased, straight: the first frame is the start, the last is the end, every one on the segment")
    func frames() {
        let size = CursorGeometry.windowSize
        let start = CGRect(origin: CGPoint(x: 0, y: 0), size: size)
        let end = CGRect(origin: CGPoint(x: 300, y: 150), size: size)
        #expect(CursorGeometry.frame(from: start, to: end, progress: 0) == start)
        #expect(CursorGeometry.frame(from: start, to: end, progress: 1) == end)
        for step in 0...20 {
            let frame = CursorGeometry.frame(from: start, to: end, progress: Double(step) / 20)
            #expect(abs(frame.minY * 2 - frame.minX) < 0.0001)
            #expect(frame.size == size)
        }
        #expect(CursorGeometry.eased(0) == 0)
        #expect(CursorGeometry.eased(1) == 1)
        #expect(CursorGeometry.eased(0.5) == 0.5)
        #expect(CursorGeometry.eased(0.1) < 0.1)
        #expect(CursorGeometry.glideDuration(from: start, to: start) == CursorGeometry.minGlide)
        #expect(CursorGeometry.glideDuration(from: start, to: CGRect(origin: CGPoint(x: 5000, y: 0), size: size)) == CursorGeometry.maxGlide)
    }

    @Test("Random start and target pairs: when a glide is allowed, no frame along it touches the box or contains the hit point")
    func randomPaths() throws {
        var random = SeededRandom(seed: 42)
        var glides = 0
        var refused = 0
        for _ in 0..<1500 {
            func randomFrame() -> CGRect {
                let width = CGFloat.random(in: 4...300, using: &random)
                let height = CGFloat.random(in: 4...200, using: &random)
                return CGRect(x: CGFloat.random(in: 0...(1440 - width), using: &random),
                              y: CGFloat.random(in: 0...(900 - height), using: &random), width: width, height: height)
            }
            let previous = randomFrame()
            let target = randomFrame()
            let previousAction: Action = Bool.random(using: &random) ? .press(1) : .clickPoint(x: Int(previous.midX), y: Int(previous.midY))
            let action: Action = Bool.random(using: &random) ? .clickElement(2) : .clickPoint(x: Int(target.midX), y: Int(target.midY))
            let start = try #require(CursorGeometry.resting(keepOut: CursorGeometry.keepOut(for: previousAction, frame: previous), screens: [Self.screen]))
            let boxes = CursorGeometry.keepOut(for: action, frame: target)
            let end = try #require(CursorGeometry.resting(keepOut: boxes, screens: [Self.screen]))
            guard CursorGeometry.pathIsClear(from: start.frame, to: end.frame, keepOut: boxes) else {
                refused += 1
                continue
            }
            glides += 1
            for step in 0...400 {
                let frame = CursorGeometry.frame(from: start.frame, to: end.frame, progress: CursorGeometry.eased(Double(step) / 400))
                for box in boxes {
                    #expect(!frame.intersects(box))
                    #expect(!frame.contains(box.centre))
                }
                #expect(!frame.contains(target.centre))
            }
        }
        #expect(glides > 500)
        #expect(refused > 50)
    }

    @Test("Several keep-out boxes: the path must clear all of them")
    func severalBoxes() {
        let size = CursorGeometry.windowSize
        let start = CGRect(origin: CGPoint(x: 0, y: 0), size: size)
        let end = CGRect(origin: CGPoint(x: 400, y: 0), size: size)
        let clear = CGRect(x: 100, y: 300, width: 44, height: 44)
        let onTheWay = CGRect(x: 200, y: 10, width: 44, height: 44)
        #expect(CursorGeometry.pathIsClear(from: start, to: end, keepOut: [clear]))
        #expect(!CursorGeometry.pathIsClear(from: start, to: end, keepOut: [clear, onTheWay]))
        #expect(!CursorGeometry.pathIsClear(from: start, to: CGRect(origin: CGPoint(x: 1, y: 1), size: CGSize(width: 10, height: 10)), keepOut: []))
    }
}

@Suite("Cursor geometry: pointer gestures (two keep-out boxes)")
struct CursorGestureGeometryTests {
    static let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    private func square(_ x: CGFloat, _ y: CGFloat) -> CGRect {
        CGRect(x: x - 22, y: y - 22, width: 44, height: 44)
    }

    @Test("A pointer click keeps out its point like a click; a move too; a drag keeps out both ends (Kit's frame first)")
    func boxes() throws {
        #expect(CursorGeometry.keepOut(for: .pointerClick(x: 640, y: 360, button: .right, count: 2, modifiers: [.cmd]), frame: nil)
            == [square(640, 360)])
        #expect(CursorGeometry.keepOut(for: .movePointer(x: 10, y: 20), frame: nil) == [square(10, 20)])
        let drag = Action.drag(fromX: 100, fromY: 120, toX: 500, toY: 300, modifiers: [])
        #expect(CursorGeometry.keepOut(for: drag, frame: nil) == [square(100, 120), square(500, 300)])
        let start = CGRect(x: 60, y: 100, width: 120, height: 40)
        #expect(CursorGeometry.keepOut(for: drag, frame: start) == [start.insetBy(dx: -2, dy: -2), square(100, 120), square(500, 300)])
        let ends = try #require(CursorGeometry.dragEnds(of: drag))
        #expect(ends.from == CGPoint(x: 100, y: 120) && ends.to == CGPoint(x: 500, y: 300))
        #expect(CursorGeometry.dragEnds(of: .press(1)) == nil)
    }

    @Test("A stroke keeps out its two ends, press and hold its point; its way goes through the points between, in the platform's time")
    func strokes() throws {
        func stroke(_ points: [(Int, Int)], holdMs: Int = 0) -> Action {
            .stroke(points: points.map { StrokePoint(x: $0.0, y: $0.1) }, holdMs: holdMs, smooth: false, modifiers: [])
        }
        let bent = stroke([(100, 100), (400, 100), (400, 500)])
        #expect(CursorGeometry.keepOut(for: bent, frame: nil) == [square(100, 100), square(400, 500)])
        #expect(CursorGeometry.keepOut(for: stroke([(640, 360)], holdMs: 900), frame: nil) == [square(640, 360)])
        #expect(CursorGeometry.dragEnds(of: stroke([(640, 360)])) == nil)
        let way = try #require(CursorGeometry.way(of: bent))
        #expect(way.points == [CGPoint(x: 100, y: 100), CGPoint(x: 400, y: 100), CGPoint(x: 400, y: 500)])
        // 60 ms held, 70 steps of 8 ms, 80 ms over the end.
        #expect(abs(way.duration - 0.7) < 0.0001)
        #expect(abs(try #require(CursorGeometry.way(of: stroke([(0, 0), (9000, 0)], holdMs: 500))).duration - 2.98) < 0.0001)
        let drag = Action.drag(fromX: 100, fromY: 120, toX: 600, toY: 120, modifiers: [])
        #expect(try #require(CursorGeometry.way(of: drag)).points == [CGPoint(x: 100, y: 120), CGPoint(x: 600, y: 120)])
        #expect(CursorGeometry.way(of: .press(1)) == nil)
    }

    @Test("Resting by a chosen box (the drag's start) keeps clear of every box")
    func anchored() throws {
        let boxes = [square(300, 300), square(340, 330)]
        let byStart = try #require(CursorGeometry.resting(anchor: boxes[0], keepOut: boxes, screens: [Self.screen]))
        let byEnd = try #require(CursorGeometry.resting(keepOut: boxes, screens: [Self.screen]))
        #expect(byStart != byEnd)
        for rest in [byStart, byEnd] {
            #expect(boxes.allSatisfy { !rest.frame.intersects($0) })
        }
        // The start's own bottom-right spot lies on the end's box: another corner of the start.
        #expect(byStart.corner != .bottomRight)
        #expect(CursorGeometry.resting(anchor: boxes[0], keepOut: boxes, screens: [Self.screen], from: nil) == byStart)
    }

    @Test("A drag's travel takes about as long as the platform's drag: 60 ms + 10…30 steps of 15 ms + 80 ms")
    func dragDuration() {
        #expect(abs(CursorGeometry.dragDuration(from: .zero, to: CGPoint(x: 10, y: 0)) - 0.29) < 0.0001)
        #expect(abs(CursorGeometry.dragDuration(from: .zero, to: CGPoint(x: 500, y: 0)) - 0.44) < 0.0001)
        #expect(abs(CursorGeometry.dragDuration(from: .zero, to: CGPoint(x: 5000, y: 0)) - 0.59) < 0.0001)
    }

    @Test("Random drags: both rests touch neither end; an allowed travel never touches either end")
    func randomDrags() throws {
        var random = SeededRandom(seed: 99)
        var travels = 0
        var jumps = 0
        for _ in 0..<1500 {
            let from = CGPoint(x: CGFloat.random(in: 30...1410, using: &random), y: CGFloat.random(in: 30...870, using: &random))
            let to = CGPoint(x: CGFloat.random(in: 30...1410, using: &random), y: CGFloat.random(in: 30...870, using: &random))
            let drag = Action.drag(fromX: Int(from.x), fromY: Int(from.y), toX: Int(to.x), toY: Int(to.y), modifiers: [])
            let boxes = CursorGeometry.keepOut(for: drag, frame: nil)
            guard let start = CursorGeometry.resting(anchor: boxes[0], keepOut: boxes, screens: [Self.screen]),
                  let end = CursorGeometry.resting(anchor: boxes[1], keepOut: boxes, screens: [Self.screen], from: start.frame)
            else { continue }
            for rest in [start, end] {
                #expect(boxes.allSatisfy { !rest.frame.intersects($0) })
            }
            guard CursorGeometry.pathIsClear(from: start.frame, to: end.frame, keepOut: boxes) else {
                jumps += 1
                continue
            }
            travels += 1
            for step in 0...200 {
                let frame = CursorGeometry.frame(from: start.frame, to: end.frame, progress: Double(step) / 200)
                for box in boxes {
                    #expect(!frame.intersects(box))
                }
                #expect(!frame.contains(from) && !frame.contains(to))
            }
        }
        #expect(travels > 500)
        #expect(jumps > 20)
    }
}

@Suite("Cursor: drawing")
struct CursorDrawingTests {
    @Test("The arrow's tip is where the geometry says, for every corner; the arrow stays inside the window")
    func tipMatches() {
        let rect = CGRect(origin: .zero, size: CursorGeometry.windowSize)
        for corner in CursorCorner.allCases {
            let placement = CursorPlacement(frame: CGRect(origin: CGPoint(x: 500, y: 300), size: CursorGeometry.windowSize), corner: corner)
            let tip = CursorArrow.tip(in: rect, corner: corner)
            let expected = CursorGeometry.tip(of: placement)
            #expect(abs(tip.x + 500 - expected.x) < 0.01 && abs(tip.y + 300 - expected.y) < 0.01, "\(corner)")
            let bounds = CursorArrow(corner: corner).path(in: rect).boundingRect
            #expect(rect.insetBy(dx: 1, dy: 1).contains(bounds), "\(corner)")
        }
    }

    @Test("Screens in contract points: the flip is its own inverse")
    func screens() {
        let appKit = CGRect(x: 1440, y: -180, width: 1920, height: 1080)
        let topLeft = ScreenGeometry.topLeftRect(fromAppKit: appKit, mainScreenHeight: 900)
        #expect(topLeft == CGRect(x: 1440, y: 0, width: 1920, height: 1080))
        #expect(ScreenGeometry.appKitRect(fromTopLeft: topLeft, mainScreenHeight: 900) == appKit)
    }
}
