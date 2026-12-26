// OnlySky's drawn cursor (dry-run and Guida): it glides to each action's target, rests while the turn goes on, and
// fades out after it. Every frame it publishes keeps clear of the current action's keep-out boxes, from the
// moment `willPerform` is applied; denials and failures remove it at once. In Azione it does not follow the
// actions: the real pointer does.
import Combine
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@MainActor
private final class CursorRig {
    let scheduler = ManualScheduler()
    let model: CursorModel
    /// Every value published, with the keep-out boxes of the action current at that moment.
    var published: [(display: CursorDisplay?, boxes: [CGRect])] = []
    var boxes: [CGRect] = []
    private var subscription: AnyCancellable?

    init(mode: ExecutionMode = .dryRun, reduceMotion: Bool = false) {
        model = CursorModel(scheduler: scheduler)
        model.mode = mode
        model.reduceMotion = reduceMotion
        model.screens = [CGRect(x: 0, y: 0, width: 1440, height: 900)]
        subscription = model.$display.dropFirst().sink { [unowned self] display in
            published.append((display, boxes))
        }
    }

    /// Where the model should rest for the current boxes, coming from where it is (or was) now.
    func expectedRest(from start: CGRect?) -> CursorPlacement? {
        CursorGeometry.resting(keepOut: boxes, screens: model.screens, from: model.reduceMotion ? nil : start)
    }

    func perform(_ action: Action, frame: CGRect?) {
        let next = CursorGeometry.keepOut(for: action, frame: frame)
        if !next.isEmpty { boxes = next }
        model.apply(.willPerform(action, frame: frame))
    }

    /// Runs every pending glide step.
    func settle() {
        scheduler.advance(by: 2)
    }

    var frame: CGRect? { model.display?.frame }
}

private let button = CGRect(x: 200, y: 300, width: 80, height: 24)
private let farButton = CGRect(x: 900, y: 600, width: 60, height: 24)

@Suite("Cursor: glide, rest, fade")
@MainActor
struct CursorBehaviourTests {
    @Test("Azione: nothing on any action, before or after it (the real pointer goes there)")
    func azione() {
        let rig = CursorRig(mode: .act)
        let double = Action.pointerClick(x: 400, y: 300, button: .left, count: 2, modifiers: [])
        let drag = Action.drag(fromX: 300, fromY: 300, toX: 900, toY: 500, modifiers: [])
        for action in [Action.press(4), .clickElement(9), .clickPoint(x: 400, y: 300), double, drag, .movePointer(x: 10, y: 10), .type(element: 2, text: "x")] {
            rig.perform(action, frame: button)
            rig.settle()
            rig.model.apply(.performed(action, .ok))
            rig.settle()
        }
        rig.model.apply(.finished(Sample.record))
        #expect(rig.published.isEmpty)
        #expect(rig.scheduler.pendingCount == 0)
    }

    @Test("Azione: Guida's mark still shows, and goes when OnlySky acts by itself")
    func markInAzione() throws {
        let rig = CursorRig(mode: .act)
        let square = CursorGeometry.keepOut(points: [CGPoint(x: 240, y: 312)])
        let placement = try #require(CursorGeometry.resting(keepOut: square, screens: rig.model.screens))
        rig.model.showMark(placement, keepOut: square)
        #expect(rig.frame == placement.frame)
        rig.perform(.press(4), frame: farButton)
        #expect(rig.model.display == nil)
        #expect(!rig.model.markActive)
    }

    @Test("First action: appears at rest by the target (with a fade)")
    func firstAction() throws {
        let rig = CursorRig()
        rig.perform(.press(4), frame: button)
        let display = try #require(rig.model.display)
        let rest = try #require(CursorGeometry.resting(keepOut: rig.boxes, screens: rig.model.screens))
        #expect(display.frame == rest.frame)
        #expect(display.corner == rest.corner)
        #expect(display.appearance == 1)
        #expect(rig.scheduler.pendingCount == 0)
    }

    @Test("Next action: glides from where it rests, eased, in steps, to the new spot; no new fade")
    func glides() throws {
        let rig = CursorRig()
        rig.perform(.press(4), frame: button)
        let start = try #require(rig.frame)
        rig.perform(.clickElement(9), frame: farButton)
        let end = try #require(rig.expectedRest(from: start)).frame
        #expect(rig.frame == start)
        #expect(rig.model.display?.isGliding == true)
        rig.settle()
        #expect(rig.frame == end)
        #expect(rig.model.display?.isGliding == false)
        #expect(rig.model.display?.appearance == 1)
        let frames = rig.published.compactMap(\.display?.frame)
        #expect(frames.count > 8)
        #expect(rig.scheduler.pendingCount == 0)
    }

    @Test("No clear path (it rests where the next target is): no glide, it moves there at once and fades in")
    func snapsWhenCrossing() throws {
        let rig = CursorRig()
        rig.perform(.press(1), frame: CGRect(x: 100, y: 100, width: 40, height: 20))
        let start = try #require(rig.frame)
        // The next target covers where the cursor rests.
        let under = CGRect(x: 130, y: 110, width: 200, height: 120)
        rig.perform(.clickElement(2), frame: under)
        #expect(rig.boxes.contains { $0.intersects(start) })
        let end = try #require(CursorGeometry.resting(keepOut: rig.boxes, screens: rig.model.screens)).frame
        #expect(rig.frame == end)
        #expect(rig.model.display?.appearance == 2)
        #expect(rig.model.display?.isGliding == false)
        #expect(rig.scheduler.pendingCount == 0)
    }

    @Test("Reduce Motion: never glides; it appears at the target")
    func reduceMotion() throws {
        let rig = CursorRig(reduceMotion: true)
        rig.perform(.press(4), frame: button)
        rig.perform(.clickElement(9), frame: farButton)
        let end = try #require(CursorGeometry.resting(keepOut: rig.boxes, screens: rig.model.screens)).frame
        #expect(rig.frame == end)
        #expect(rig.scheduler.pendingCount == 0)
    }

    @Test("Rests 1.2 s after the turn, then fades")
    func dryRun() {
        #expect(CursorModel.restAfterTurn == 1.2)
        #expect(CursorModel.fadeDuration == 0.25)
        let rig = CursorRig()
        rig.perform(.press(4), frame: button)
        rig.model.apply(.skipped("dry-run"))
        rig.model.apply(.performed(.press(4), .ok))
        rig.model.apply(.state(.acting))
        #expect(rig.model.display != nil)
        rig.model.apply(.finished(Sample.record))
        rig.scheduler.advance(by: CursorModel.restAfterTurn - 0.01)
        #expect(rig.model.display?.isFadingOut == false)
        rig.scheduler.advance(by: 0.01)
        #expect(rig.model.display?.isFadingOut == true)
        rig.scheduler.advance(by: CursorModel.fadeDuration)
        #expect(rig.model.display == nil)
    }

    @Test("Rests while the turn goes on (thinking, the next step); a new action during the fade takes it back")
    func restAndFade() {
        let rig = CursorRig()
        rig.perform(.press(4), frame: button)
        rig.model.apply(.performed(.press(4), .ok))
        rig.model.apply(.state(.thinking))
        rig.scheduler.advance(by: 30)
        #expect(rig.model.display != nil)
        rig.model.apply(.state(.idle))
        rig.scheduler.advance(by: CursorModel.restAfterTurn)
        #expect(rig.model.display?.isFadingOut == true)
        // A new action during the fade takes it back.
        rig.perform(.clickElement(9), frame: farButton)
        #expect(rig.model.display?.isFadingOut == false)
        rig.settle()
        rig.scheduler.advance(by: 30)
        #expect(rig.model.display != nil)
        rig.model.apply(.finished(Sample.record))
        rig.scheduler.advance(by: CursorModel.restAfterTurn + CursorModel.fadeDuration)
        #expect(rig.model.display == nil)
    }

    @Test("A denial, a failure or a stale target removes it at once, mid-glide too")
    func removals() {
        for end: SessionEvent in [.denied(.press(9), "no"), .failed("x"), .performed(.press(9), .staleTarget),
                                  .performed(.press(9), .failed("x"))] {
            let rig = CursorRig()
            rig.perform(.press(4), frame: button)
            rig.perform(.press(9), frame: farButton)
            rig.scheduler.advance(by: 0.05)
            rig.model.apply(end)
            #expect(rig.model.display == nil, "\(end)")
            #expect(rig.scheduler.pendingCount == 0, "\(end)")
        }
    }

    @Test("Actions not aimed at a point (keys, typing into focus, scroll, open) leave it where it rests")
    func noTarget() {
        let rig = CursorRig()
        rig.perform(.press(4), frame: button)
        let frame = rig.frame
        for action: Action in [.key(KeyChord(modifiers: [.cmd], key: "s")), .type(element: nil, text: "x"), .scroll(.down, amount: 2), .open(app: "Safari")] {
            rig.model.apply(.willPerform(action, frame: nil))
            #expect(rig.frame == frame, "\(action)")
        }
    }

    @Test("Session rebuilt: gone at once")
    func reset() {
        let rig = CursorRig()
        rig.perform(.press(4), frame: button)
        rig.perform(.press(9), frame: farButton)
        rig.model.reset()
        #expect(rig.model.display == nil)
        #expect(rig.scheduler.pendingCount == 0)
    }
}

@Suite("Cursor: pointer gestures")
@MainActor
struct CursorGestureTests {
    @Test("A drag: to the start, then along to the end over about the drag's time; never over either end")
    func drag() throws {
        let rig = CursorRig()
        let drag = Action.drag(fromX: 300, fromY: 300, toX: 900, toY: 500, modifiers: [])
        rig.perform(drag, frame: nil)
        let boxes = rig.boxes
        #expect(boxes.count == 2)
        let start = try #require(CursorGeometry.resting(anchor: boxes[0], keepOut: boxes, screens: rig.model.screens))
        let end = try #require(CursorGeometry.resting(anchor: boxes[1], keepOut: boxes, screens: rig.model.screens, from: start.frame))
        #expect(rig.frame == start.frame)
        #expect(rig.model.display?.isGliding == true)
        let travel = CursorGeometry.dragDuration(from: CGPoint(x: 300, y: 300), to: CGPoint(x: 900, y: 500))
        rig.scheduler.advance(by: travel / 2)
        let midway = try #require(rig.frame)
        #expect(midway != start.frame && midway != end.frame)
        // Still on its way just before the drag's time is up (a plain glide would be there already).
        rig.scheduler.advance(by: travel / 2 - 0.05)
        #expect(rig.model.display?.isGliding == true)
        #expect(rig.frame != end.frame)
        rig.scheduler.advance(by: 0.1)
        #expect(rig.frame == end.frame)
        #expect(rig.model.display?.isGliding == false)
        #expect(rig.scheduler.pendingCount == 0)
        for (display, current) in rig.published {
            guard let display else { continue }
            for box in current {
                #expect(!display.frame.intersects(box))
            }
        }
    }

    @Test("A stroke: along its points, beside them, in about the stroke's time; never over either end")
    func stroke() throws {
        let rig = CursorRig()
        let corner = [StrokePoint(x: 300, y: 300), StrokePoint(x: 900, y: 300), StrokePoint(x: 900, y: 700)]
        let stroke = Action.stroke(points: corner, holdMs: 0, smooth: false, modifiers: [])
        rig.perform(stroke, frame: nil)
        let start = try #require(rig.frame)
        rig.settle()
        #expect(rig.model.display?.isGliding == false)
        let frames = rig.published.compactMap { $0.display?.frame }
        // It turned where the stroke turns: a straight way from end to end would pass far from there.
        let turn = CGPoint(x: start.minX + 600, y: start.minY)
        #expect(frames.contains { hypot($0.minX - turn.x, $0.minY - turn.y) < 2 })
        #expect(frames.allSatisfy { frame in rig.boxes.allSatisfy { !frame.intersects($0) } })
        #expect(rig.model.display?.appearance == 1)
        #expect(rig.scheduler.pendingCount == 0)
    }

    @Test("A drag under Reduce Motion: it appears by the end")
    func dragReduceMotion() throws {
        let rig = CursorRig(reduceMotion: true)
        let drag = Action.drag(fromX: 300, fromY: 300, toX: 900, toY: 500, modifiers: [])
        rig.perform(drag, frame: nil)
        let end = try #require(CursorGeometry.resting(keepOut: rig.boxes, screens: rig.model.screens))
        #expect(rig.frame == end.frame)
        #expect(rig.scheduler.pendingCount == 0)
    }
}

@Suite("Cursor: never over the point being hit-tested")
@MainActor
struct CursorSafetyTests {
    @Test("Stays on «acting» (Kit clears the overlays at the points it hit-tests); clear(boxes:) puts it out of the way only when near")
    func clearing() throws {
        let rig = CursorRig()
        rig.perform(.press(4), frame: button)
        rig.model.apply(.performed(.press(4), .ok))
        let spot = try #require(rig.frame)
        rig.model.apply(.state(.acting))
        #expect(rig.frame == spot)
        // A point far away: it stays.
        rig.model.clear(boxes: CursorGeometry.keepOut(points: [CGPoint(x: 1000, y: 700)]))
        #expect(rig.frame == spot)
        // A point next to it: out at once, its spot remembered.
        rig.model.clear(boxes: CursorGeometry.keepOut(points: [CGPoint(x: spot.midX, y: spot.maxY + 10)]))
        #expect(rig.model.display == nil)
        #expect(rig.scheduler.pendingCount == 0)
        rig.perform(.clickElement(9), frame: farButton)
        #expect(rig.frame == spot)
        rig.settle()
        #expect(rig.frame == rig.expectedRest(from: spot)?.frame)
        // Mid-glide too.
        rig.perform(.press(4), frame: button)
        rig.scheduler.advance(by: 0.05)
        let midway = try #require(rig.frame)
        rig.model.clear(boxes: [midway.insetBy(dx: 5, dy: 5)])
        #expect(rig.model.display == nil)
        #expect(rig.scheduler.pendingCount == 0)
    }

    @Test("A confirmation's frame under the cursor: out of the way while the panel is up")
    func confirmation() {
        let rig = CursorRig()
        rig.perform(.press(4), frame: button)
        let under = rig.frame.map { $0.insetBy(dx: -4, dy: -4) }
        rig.model.confirmationShown(frame: CGRect(x: 1000, y: 100, width: 50, height: 20))
        #expect(rig.model.display != nil)
        rig.model.confirmationShown(frame: under)
        #expect(rig.model.display == nil)
        rig.model.confirmationShown(frame: nil)
        #expect(rig.model.display == nil)
    }

    @Test("Random sequences of actions, mid-glide interruptions included: no published frame ever touches the current keep-out")
    func randomSequences() {
        var random = SeededRandom(seed: 2026)
        var checked = 0
        for _ in 0..<150 {
            let rig = CursorRig()
            for _ in 0..<8 {
                let width = CGFloat.random(in: 4...240, using: &random)
                let height = CGFloat.random(in: 4...160, using: &random)
                let frame = CGRect(x: CGFloat.random(in: 0...(1440 - width), using: &random),
                                   y: CGFloat.random(in: 0...(900 - height), using: &random), width: width, height: height)
                let x = Int(frame.midX)
                let y = Int(frame.midY)
                let action: Action
                switch Int.random(in: 0..<6, using: &random) {
                case 0: action = .press(1)
                case 1: action = .clickPoint(x: x, y: y)
                case 2: action = .pointerClick(x: x, y: y, button: .right, count: Int.random(in: 1...3, using: &random), modifiers: [])
                case 3: action = .movePointer(x: x, y: y)
                case 4:
                    let more = (0..<Int.random(in: 0...30, using: &random)).map { _ in
                        StrokePoint(x: Int.random(in: 30...1410, using: &random), y: Int.random(in: 30...870, using: &random))
                    }
                    action = .stroke(points: [StrokePoint(x: x, y: y)] + more, holdMs: 0, smooth: false, modifiers: [])
                default:
                    action = .drag(fromX: x, fromY: y, toX: Int.random(in: 30...1410, using: &random), toY: Int.random(in: 30...870, using: &random), modifiers: [])
                }
                rig.perform(action, frame: frame)
                rig.scheduler.advance(by: Double.random(in: 0...0.5, using: &random))
                if Bool.random(using: &random) { rig.model.apply(.performed(action, .ok)) }
                if Int.random(in: 0..<4, using: &random) == 0 { rig.model.apply(.state(.thinking)) }
            }
            rig.settle()
            for (display, boxes) in rig.published {
                guard let display else { continue }
                for box in boxes {
                    #expect(!display.frame.intersects(box))
                    #expect(!display.frame.contains(CGPoint(x: box.midX, y: box.midY)))
                    checked += 1
                }
            }
        }
        #expect(checked > 2000)
    }
}
