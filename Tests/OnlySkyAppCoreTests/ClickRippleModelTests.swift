// Azione: the real pointer goes to every target by itself, so OnlySky draws only the click, where it was
// performed: a ripple around the point. Nothing on `willPerform`, nothing left after, and never anything on a
// point between an action's `willPerform` and its outcome (it would make the click fail as `.staleTarget`).
import Combine
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@MainActor
private final class RippleRig {
    let scheduler = ManualScheduler()
    let model: ClickRippleModel
    let clearance = OverlayClearance()

    init(mode: ExecutionMode = .act) {
        model = ClickRippleModel(scheduler: scheduler)
        model.mode = mode
        clearance.add(model)
    }

    /// An action as Kit runs it: `willPerform`, the points cleared, then its outcome.
    func run(_ action: Action, frame: CGRect? = nil, cleared points: [CGPoint] = [], outcome: ActionOutcome = .ok) {
        model.apply(.willPerform(action, frame: frame))
        clearance.clear(points: points)
        model.apply(.performed(action, outcome))
    }
}

private let button = CGRect(x: 200, y: 300, width: 80, height: 24)
private let centre = CGPoint(x: 240, y: 312)

@Suite("Azione: the click's ripple")
@MainActor
struct ClickRippleModelTests {
    @Test("Drawn when the click is performed, not before, around its point; gone 0.45 s later with nothing left")
    func click() throws {
        let rig = RippleRig()
        let action = Action.clickPoint(x: 400, y: 300)
        rig.model.apply(.willPerform(action, frame: CGRect(x: 388, y: 288, width: 24, height: 24)))
        #expect(rig.model.display == nil)
        rig.clearance.clear(points: [CGPoint(x: 400, y: 300)])
        #expect(rig.model.display == nil)
        rig.model.apply(.performed(action, .ok))
        let display = try #require(rig.model.display)
        #expect(display.point == CGPoint(x: 400, y: 300))
        #expect(display.clicks == 1)
        #expect(display.button == .left)
        #expect(display.frame == CGRect(x: 400 - ClickRippleDisplay.side / 2, y: 300 - ClickRippleDisplay.side / 2,
                                        width: ClickRippleDisplay.side, height: ClickRippleDisplay.side))
        #expect(ClickRippleDisplay.duration(clicks: 1) == 0.45)
        rig.scheduler.advance(by: 0.44)
        #expect(rig.model.display != nil)
        rig.scheduler.advance(by: 0.01)
        #expect(rig.model.display == nil)
        #expect(rig.scheduler.pendingCount == 0)
    }

    @Test("Double, triple and right clicks keep their count and button; a longer count lasts a little longer")
    func countsAndButtons() {
        let rig = RippleRig()
        rig.run(.pointerClick(x: 400, y: 300, button: .left, count: 2, modifiers: []))
        #expect(rig.model.display?.clicks == 2)
        rig.scheduler.advance(by: ClickRippleDisplay.duration(clicks: 1) + 0.01)
        #expect(rig.model.display != nil)
        rig.scheduler.advance(by: ClickRippleDisplay.duration(clicks: 2) - ClickRippleDisplay.duration(clicks: 1))
        #expect(rig.model.display == nil)
        rig.run(.pointerClick(x: 900, y: 500, button: .right, count: 1, modifiers: [.cmd]))
        #expect(rig.model.display?.button == .right)
        #expect(rig.model.display?.clicks == 1)
        rig.run(.pointerClick(x: 200, y: 600, button: .left, count: 3, modifiers: []))
        #expect(rig.model.display?.clicks == 3)
        #expect(rig.model.display?.point == CGPoint(x: 200, y: 600))
        #expect(abs(ClickRippleDisplay.duration(clicks: 3) - 0.69) < 0.0001)
    }

    @Test("An element's click: the point Kit cleared for it (the centre of its visible part), never a guess from its frame")
    func element() {
        for action in [Action.press(4), .clickElement(4)] {
            let rig = RippleRig()
            let visible = CGPoint(x: 220, y: 312)            // half the button is scrolled out of view
            rig.run(action, frame: button, cleared: [visible])
            #expect(rig.model.display?.point == visible)
            rig.model.reset()
            rig.run(action, frame: button)                   // no point given: nothing drawn
            #expect(rig.model.display == nil)
        }
        // A point cleared for the check before the action is not the action's own.
        let rig = RippleRig()
        rig.clearance.clear(points: [centre])
        rig.run(.press(4), frame: button)
        #expect(rig.model.display == nil)
    }

    @Test("A drag: one ripple at the drop")
    func drag() {
        let rig = RippleRig()
        rig.run(.drag(fromX: 300, fromY: 300, toX: 900, toY: 500, modifiers: []), cleared: [CGPoint(x: 300, y: 300), CGPoint(x: 900, y: 500)])
        #expect(rig.model.display?.point == CGPoint(x: 900, y: 500))
        #expect(rig.model.display?.clicks == 1)
    }

    @Test("Press and hold: one ripple where it was; a stroke: none, what it drew is there to see")
    func strokes() {
        let rig = RippleRig()
        rig.run(.stroke(points: [StrokePoint(x: 300, y: 300)], holdMs: 500, smooth: false, modifiers: []), cleared: [CGPoint(x: 300, y: 300)])
        #expect(rig.model.display?.point == CGPoint(x: 300, y: 300))
        let drawing = RippleRig()
        let stroke = Action.stroke(points: [StrokePoint(x: 300, y: 300), StrokePoint(x: 900, y: 500)], holdMs: 0, smooth: false, modifiers: [])
        drawing.run(stroke, cleared: [CGPoint(x: 300, y: 300), CGPoint(x: 900, y: 500)])
        #expect(drawing.model.display == nil)
    }

    @Test("Moves, keys, typing, scrolling, opening, waiting: none")
    func noClick() {
        let rig = RippleRig()
        let actions: [Action] = [.movePointer(x: 10, y: 10), .key(KeyChord(modifiers: [.cmd], key: "s")), .type(element: 2, text: "x"),
                                 .type(element: nil, text: "x"), .scroll(.down, amount: 1), .open(app: "Safari"), .wait(ms: 10), .say("x")]
        for action in actions {
            rig.run(action, frame: button, cleared: [centre])
            #expect(rig.model.display == nil, "\(action)")
        }
    }

    @Test("Only a click that went through: stale, failed, denied or cut short draw nothing, then or later")
    func onlyPerformed() {
        for end: SessionEvent in [.performed(.clickPoint(x: 400, y: 300), .staleTarget), .performed(.clickPoint(x: 400, y: 300), .failed("x")),
                                  .denied(.clickPoint(x: 400, y: 300), "no"), .finished(Sample.record), .state(.idle)] {
            let rig = RippleRig()
            rig.model.apply(.willPerform(.clickPoint(x: 400, y: 300), frame: nil))
            rig.model.apply(end)
            #expect(rig.model.display == nil, "\(end)")
            rig.model.apply(.performed(.clickPoint(x: 400, y: 300), .ok))
            #expect(rig.model.display == nil, "\(end)")
        }
    }

    @Test("Guida: never (the drawn cursor shows the target there)")
    func guida() {
        let rig = RippleRig(mode: .dryRun)
        rig.run(.clickPoint(x: 400, y: 300))
        #expect(rig.model.display == nil)
        rig.model.mode = .act
        rig.run(.clickPoint(x: 400, y: 300))
        #expect(rig.model.display != nil)
        rig.model.mode = .dryRun
        #expect(rig.model.display == nil)
    }

    @Test("Another session: gone at once")
    func reset() {
        let rig = RippleRig()
        rig.run(.clickPoint(x: 400, y: 300))
        rig.model.reset()
        #expect(rig.model.display == nil)
        #expect(rig.scheduler.pendingCount == 0)
    }

    @Test("Two clicks on the same spot in a row are two ripples")
    func repeated() {
        let rig = RippleRig()
        rig.run(.clickPoint(x: 400, y: 300))
        let first = rig.model.display
        rig.run(.clickPoint(x: 400, y: 300), cleared: [CGPoint(x: 400, y: 300)])
        #expect(rig.model.display != nil)
        #expect(rig.model.display != first)
        rig.scheduler.advance(by: 0.44)
        #expect(rig.model.display != nil)
    }
}

@Suite("Azione: the ripple is never on a point being hit-tested")
@MainActor
struct ClickRippleSafetyTests {
    @Test("Clearing a point near it takes it out before `clear` returns; one elsewhere leaves it")
    func clearing() {
        let rig = RippleRig()
        rig.run(.clickPoint(x: 400, y: 300))
        rig.clearance.clear(points: [CGPoint(x: 800, y: 300)])
        #expect(rig.model.display != nil)
        rig.clearance.clear(points: [CGPoint(x: 420, y: 310)])
        #expect(rig.model.display == nil)
        #expect(rig.scheduler.pendingCount == 0)
    }

    @Test("The next action's `willPerform` near it takes it out too, before Kit clears")
    func nextAction() {
        let rig = RippleRig()
        rig.run(.press(4), frame: button, cleared: [centre])
        #expect(rig.model.display != nil)
        rig.model.apply(.willPerform(.clickElement(5), frame: button.offsetBy(dx: 60, dy: 0)))
        #expect(rig.model.display == nil)
    }

    @Test("While an action is under way nothing is drawn, whatever else arrives (another action's end, the voice, an aside)")
    func inFlight() {
        let rig = RippleRig()
        let first = Action.clickPoint(x: 400, y: 300)
        let second = Action.clickPoint(x: 402, y: 300)
        rig.model.apply(.willPerform(second, frame: nil))
        rig.clearance.clear(points: [CGPoint(x: 402, y: 300)])
        for event: SessionEvent in [.performed(first, .ok), .performed(.wait(ms: 5), .ok), .skipped("x"), .failed("x"), .state(.acting),
                                    .aside("Ciao", done: true), .replyPartial("x"), .instructionQueued("x"), .spoke("x")] {
            rig.model.apply(event)
            #expect(rig.model.display == nil, "\(event)")
            rig.scheduler.advance(by: 0.4)
            #expect(rig.model.display == nil, "\(event)")
        }
        rig.model.apply(.performed(second, .ok))
        #expect(rig.model.display?.point == CGPoint(x: 402, y: 300))
    }

    @Test("Random runs: from each `willPerform` to its outcome no ripple lies on the action's points")
    func random() {
        var random = SeededRandom(seed: 25)
        for _ in 0..<200 {
            let rig = RippleRig()
            for _ in 0..<10 {
                let point = CGPoint(x: Int.random(in: 0...300, using: &random), y: Int.random(in: 0...200, using: &random))
                let action: Action = Bool.random(using: &random)
                    ? .clickPoint(x: Int(point.x), y: Int(point.y)) : .press(Int.random(in: 1...3, using: &random))
                let frame = CGRect(x: point.x - 12, y: point.y - 12, width: 24, height: 24)
                rig.model.apply(.willPerform(action, frame: frame))
                #expect(rig.model.display?.frame.contains(point) != true)
                rig.clearance.clear(points: [point])
                for _ in 0..<3 {
                    #expect(rig.model.display.map { $0.frame.intersects(OverlayClearance.boxes(for: [point])[0]) } != true)
                    rig.scheduler.advance(by: Double.random(in: 0...0.3, using: &random))
                }
                rig.model.apply(.performed(action, Bool.random(using: &random) ? .ok : .staleTarget))
                rig.scheduler.advance(by: Double.random(in: 0...0.6, using: &random))
            }
        }
    }
}

@Suite("Azione: the ripple's drawing")
struct ClickRippleDrawingTests {
    @Test("One ring per click, each starting 0.12 s after the one before, growing and fading inside the window")
    func rings() {
        for clicks in 1...3 {
            let start = ClickRippleView.rings(progress: 0, clicks: clicks, reduceMotion: false)
            #expect(start.count == 1)
            let end = ClickRippleView.rings(progress: 1, clicks: clicks, reduceMotion: false)
            #expect(end.allSatisfy { $0.opacity < 0.01 })
            var most = 0
            for step in 0...100 {
                let rings = ClickRippleView.rings(progress: Double(step) / 100, clicks: clicks, reduceMotion: false)
                most = max(most, rings.count)
                #expect(rings.allSatisfy { $0.radius + ClickRippleView.lineWidth / 2 <= ClickRippleDisplay.side / 2 })
                #expect(rings.allSatisfy { (0...1).contains($0.opacity) })
            }
            #expect(most == clicks)
        }
    }

    @Test("Reduce Motion: as many still rings, which only fade")
    func still() {
        let start = ClickRippleView.rings(progress: 0, clicks: 3, reduceMotion: true)
        let later = ClickRippleView.rings(progress: 0.6, clicks: 3, reduceMotion: true)
        #expect(start.count == 3)
        #expect(Set(start.map(\.radius)).count == 3)
        #expect(start.map(\.radius) == later.map(\.radius))
        #expect(later[0].opacity < start[0].opacity)
        #expect(start.allSatisfy { $0.radius + ClickRippleView.lineWidth / 2 <= ClickRippleDisplay.side / 2 })
    }

    @Test("The right click's menu mark sits inside the window, clear of the pointer (which hangs down and right of its tip)")
    func menuMark() {
        let window = CGRect(x: 0, y: 0, width: ClickRippleDisplay.side, height: ClickRippleDisplay.side)
        let mark = ClickRippleView.menuMark
        #expect(window.contains(mark))
        let pointer = CGRect(x: window.midX, y: window.midY, width: 18, height: 26)
        #expect(!mark.intersects(pointer))
    }
}
