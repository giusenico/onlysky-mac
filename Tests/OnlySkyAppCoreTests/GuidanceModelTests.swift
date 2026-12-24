// Guida: on `guidancePoint` OnlySky's cursor glides beside the point (Reduce Motion: it appears there) and
// stays; the note bubble shows once it has arrived. A new point replaces the mark; `guidanceCleared` fades
// it out; Esc, a session rebuild or a hit-test clearing next to it take it away at once.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@MainActor
private final class GuidanceRig {
    let scheduler = ManualScheduler()
    let cursor: CursorModel
    let model: GuidanceModel
    static let size = CGSize(width: 180, height: 34)
    static let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    init(reduceMotion: Bool = false) {
        cursor = CursorModel(scheduler: scheduler)
        cursor.mode = .dryRun
        cursor.screens = [Self.screen]
        cursor.reduceMotion = reduceMotion
        model = GuidanceModel(cursor: cursor, bubbleSize: { _ in GuidanceRig.size })
    }

    func expected(_ point: CGPoint) -> GuidanceMark {
        GuidanceGeometry.mark(point: point, bubbleSize: Self.size, screens: [Self.screen])
    }

    func settle() { scheduler.advance(by: 2) }
}

@Suite("Guidance mark: the cursor and the bubble")
@MainActor
struct GuidanceModelTests {
    let first = CGPoint(x: 600, y: 400)
    let second = CGPoint(x: 1000, y: 250)

    @Test("First point: the cursor appears beside it, the bubble with the note at once")
    func firstPoint() throws {
        let rig = GuidanceRig()
        rig.model.apply(.guidancePoint(point: first, note: "Clicca su «Wi-Fi»"))
        let mark = rig.expected(first)
        #expect(rig.cursor.display?.frame == mark.cursor.frame)
        #expect(rig.cursor.display?.corner == mark.cursor.corner)
        #expect(rig.model.bubble == GuidanceBubbleDisplay(frame: mark.bubble, note: "Clicca su «Wi-Fi»", side: mark.side))
    }

    @Test("A new point replaces the mark: the bubble goes, the cursor glides, the new bubble shows on arrival")
    func replaces() throws {
        let rig = GuidanceRig()
        rig.model.apply(.guidancePoint(point: first, note: "Uno"))
        rig.model.apply(.guidancePoint(point: second, note: "Due"))
        #expect(rig.model.bubble == nil)
        #expect(rig.cursor.display?.isGliding == true)
        rig.settle()
        let mark = rig.expected(second)
        #expect(rig.cursor.display?.frame == mark.cursor.frame)
        #expect(rig.model.bubble?.note == "Due")
        #expect(rig.model.bubble?.frame == mark.bubble)
    }

    @Test("Reduce Motion: no glide, the cursor and the bubble appear at the new place")
    func reduceMotion() {
        let rig = GuidanceRig(reduceMotion: true)
        rig.model.apply(.guidancePoint(point: first, note: "Uno"))
        rig.model.apply(.guidancePoint(point: second, note: "Due"))
        #expect(rig.cursor.display?.frame == rig.expected(second).cursor.frame)
        #expect(rig.cursor.display?.isGliding == false)
        #expect(rig.model.bubble?.note == "Due")
        #expect(rig.scheduler.pendingCount == 0)
    }

    @Test("The mark stays through the end of the turn and any wait")
    func stays() {
        let rig = GuidanceRig()
        rig.model.apply(.guidancePoint(point: first, note: "Uno"))
        for event: SessionEvent in [.guidanceWaiting(true), .finished(Sample.record), .state(.idle), .state(.thinking), .guidanceWaiting(false)] {
            rig.cursor.apply(event)
            rig.model.apply(event)
        }
        rig.scheduler.advance(by: 30)
        #expect(rig.cursor.display?.isFadingOut == false)
        #expect(rig.model.bubble != nil)
    }

    @Test("Cleared: the bubble goes at once, the cursor fades; Esc and a rebuild take both away at once")
    func cleared() {
        let rig = GuidanceRig()
        rig.model.apply(.guidancePoint(point: first, note: "Uno"))
        rig.model.apply(.guidanceCleared)
        #expect(rig.model.bubble == nil)
        #expect(rig.cursor.display?.isFadingOut == true)
        rig.scheduler.advance(by: CursorModel.fadeDuration + 0.01)
        #expect(rig.cursor.display == nil)

        let esc = GuidanceRig()
        esc.model.apply(.guidancePoint(point: first, note: "Uno"))
        esc.model.apply(.escapePressed)
        #expect(esc.model.bubble == nil && esc.cursor.display == nil)

        let rebuilt = GuidanceRig()
        rebuilt.model.apply(.guidancePoint(point: first, note: "Uno"))
        rebuilt.model.reset()
        #expect(rebuilt.model.bubble == nil && rebuilt.cursor.display == nil)
        // After a clear, the turn's end fades nothing that is not there; a later point shows again.
        rebuilt.model.apply(.guidancePoint(point: second, note: "Due"))
        #expect(rebuilt.model.bubble?.note == "Due")
    }

    @Test("Esc with no mark up leaves an action's cursor alone")
    func escWithoutMark() {
        let rig = GuidanceRig()
        rig.cursor.apply(.willPerform(.press(1), frame: CGRect(x: 300, y: 300, width: 80, height: 24)))
        rig.model.apply(.escapePressed)
        #expect(rig.cursor.display != nil)
    }

    @Test("A note with nothing visible: the cursor still points, no bubble")
    func emptyNote() {
        let rig = GuidanceRig()
        rig.model.apply(.guidancePoint(point: first, note: "  \n "))
        #expect(rig.cursor.display != nil)
        #expect(rig.model.bubble == nil)
    }

    @Test("Overlay clearing: a square on the bubble takes it away; elsewhere it stays; the cursor cleared takes it too")
    func clearing() throws {
        let rig = GuidanceRig()
        rig.model.apply(.guidancePoint(point: first, note: "Uno"))
        let bubble = try #require(rig.model.bubble)
        rig.model.clear(boxes: OverlayClearance.boxes(for: [CGPoint(x: 20, y: 880)]))
        #expect(rig.model.bubble != nil)
        rig.model.clear(boxes: OverlayClearance.boxes(for: [CGPoint(x: bubble.frame.midX, y: bubble.frame.midY)]))
        #expect(rig.model.bubble == nil)
        // The next point shows it again.
        rig.model.apply(.guidancePoint(point: second, note: "Due"))
        rig.settle()
        #expect(rig.model.bubble?.note == "Due")

        let other = GuidanceRig()
        other.model.apply(.guidancePoint(point: first, note: "Uno"))
        let cursor = try #require(other.cursor.display?.frame)
        other.cursor.clear(boxes: [cursor.insetBy(dx: 4, dy: 4)])
        #expect(other.model.bubble == nil)
    }

    @Test("An action's cursor elsewhere (Guida's instant routes) takes the bubble away")
    func actionMovesCursor() {
        let rig = GuidanceRig()
        rig.model.apply(.guidancePoint(point: first, note: "Uno"))
        rig.cursor.apply(.willPerform(.press(1), frame: CGRect(x: 1000, y: 700, width: 80, height: 24)))
        #expect(rig.model.bubble == nil)
        // That cursor is the action's now: it fades after the turn like any other.
        rig.cursor.apply(.finished(Sample.record))
        rig.scheduler.advance(by: CursorModel.restAfterTurn + CursorModel.fadeDuration + 1)
        #expect(rig.cursor.display == nil)
    }

    @Test("Never over the square: every cursor frame of every glide, and the bubble, for each new point")
    func neverOverSquare() throws {
        let rig = GuidanceRig()
        var frames: [CGRect] = []
        let watch = rig.cursor.$display.sink { if let frame = $0?.frame { frames.append(frame) } }
        // First two fixed points: from the first mark (cursor below-right of 300,300) a straight glide to the
        // second (below-right of 600,600) would cross the second square; the cursor must jump there instead.
        var points = [CGPoint(x: 300, y: 300), CGPoint(x: 600, y: 600)]
        var random = SeededRandom(seed: 3)
        for _ in 0..<60 {
            points.append(CGPoint(x: CGFloat.random(in: 10...1430, using: &random), y: CGFloat.random(in: 10...890, using: &random)))
        }
        var glides = 0
        for point in points {
            frames = []
            rig.model.apply(.guidancePoint(point: point, note: "Qui"))
            rig.settle()
            let mark = rig.expected(point)
            // Something was drawn, and it ended on the mark.
            #expect(!frames.isEmpty)
            #expect(frames.last == mark.cursor.frame)
            if frames.count > 2 { glides += 1 }
            for frame in frames { #expect(!frame.intersects(mark.square), "\(point) \(frame)") }
            let bubble = try #require(rig.model.bubble)
            #expect(bubble.frame == mark.bubble)
            #expect(!bubble.frame.intersects(mark.square))
        }
        watch.cancel()
        // Glides were checked step by step, not just jumps.
        #expect(glides > 20)
    }

    @Test("The end of a guided run: one fade, no blink (the turn's end does not restart it)")
    func noBlinkAtEnd() {
        let rig = GuidanceRig()
        var fading: [Bool] = []
        let watch = rig.cursor.$display.sink { fading.append($0?.isFadingOut ?? false) }
        rig.model.apply(.guidancePoint(point: first, note: "Qui"))
        rig.settle()
        fading = []
        // As the composition delivers them: the cursor sees each event before the guide.
        for event: SessionEvent in [.guidanceWaiting(false), .guidanceCleared, .state(.idle), .finished(Sample.record)] {
            rig.cursor.apply(event)
            rig.model.apply(event)
        }
        #expect(rig.cursor.display?.isFadingOut == true)
        #expect(fading == [true])
        rig.scheduler.advance(by: CursorModel.fadeDuration + 0.01)
        #expect(rig.cursor.display == nil)
        #expect(fading == [true, false])
        rig.scheduler.advance(by: CursorModel.restAfterTurn + CursorModel.fadeDuration + 1)
        #expect(rig.cursor.display == nil)
        #expect(fading == [true, false])
        watch.cancel()
    }
}
