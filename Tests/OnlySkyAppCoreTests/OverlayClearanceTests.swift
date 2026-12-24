// Kit asks the app to clear the points it is about to hit-test (`OverlayClearing.clear(points:)`): on the
// main actor, synchronously, every OnlySky overlay within the keep-out margin of a point (the same 44 pt
// square the cursor's geometry uses) is ordered out before `clear` returns; overlays elsewhere stay.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@MainActor
private final class RecordingMember: HitTestClearing {
    var calls: [[CGRect]] = []
    func clear(boxes: [CGRect]) { calls.append(boxes) }
}

@Suite("Overlay clearing")
@MainActor
struct OverlayClearanceTests {
    @Test("Every member is asked, in order, with the 44 pt square of each point; no point, no call")
    func members() {
        let clearance = OverlayClearance()
        let first = RecordingMember()
        let second = RecordingMember()
        clearance.add(first)
        clearance.add(second)
        clearance.clear(points: [CGPoint(x: 100, y: 200), CGPoint(x: 400, y: 300)])
        let expected = [CGRect(x: 78, y: 178, width: 44, height: 44), CGRect(x: 378, y: 278, width: 44, height: 44)]
        #expect(first.calls == [expected])
        #expect(second.calls == [expected])
        clearance.clear(points: [])
        #expect(first.calls.count == 1)
    }

    @Test("A window on a point's square is ordered out; one beside it is not")
    func windows() {
        let boxes = OverlayClearance.boxes(for: [CGPoint(x: 100, y: 100)])
        #expect(OverlayClearance.mustOrderOut(windowFrame: CGRect(x: 110, y: 110, width: 28, height: 34), boxes: boxes))
        #expect(OverlayClearance.mustOrderOut(windowFrame: CGRect(x: 0, y: 0, width: 400, height: 400), boxes: boxes))
        #expect(!OverlayClearance.mustOrderOut(windowFrame: CGRect(x: 123, y: 100, width: 28, height: 34), boxes: boxes))
        #expect(!OverlayClearance.mustOrderOut(windowFrame: .zero, boxes: boxes))
    }

    @Test("The real overlays: the cursor and the ring near a point are out when clear returns; far away they stay; the bar steps aside until the action's outcome")
    func overlays() throws {
        let scheduler = ManualScheduler()
        let cursor = CursorModel(scheduler: scheduler)
        cursor.mode = .dryRun
        cursor.screens = [CGRect(x: 0, y: 0, width: 1440, height: 900)]
        let ring = RingModel()
        let bar = BarModel(scheduler: scheduler)
        bar.mode = .dryRun
        let clearance = OverlayClearance()
        clearance.add(cursor)
        clearance.add(ring)
        clearance.add(bar)

        cursor.apply(.willPerform(.press(1), frame: CGRect(x: 200, y: 200, width: 80, height: 24)))
        let cursorFrame = try #require(cursor.display?.frame)
        ring.showConfirmationTarget(CGRect(x: 900, y: 600, width: 60, height: 20))
        bar.apply(.heard("apri"))
        bar.apply(.state(.thinking))

        // Far from everything.
        clearance.clear(points: [CGPoint(x: 20, y: 880)])
        #expect(cursor.display != nil)
        #expect(ring.display != nil)

        // Next to the cursor: only the cursor goes.
        clearance.clear(points: [CGPoint(x: cursorFrame.midX, y: cursorFrame.maxY + 15)])
        #expect(cursor.display == nil)
        #expect(ring.display != nil)

        // Just beyond the ring's reach (its strips end 7 pt out, plus 2 pt): it stays; on its strip: it goes.
        clearance.clear(points: [CGPoint(x: 930, y: 652)])
        #expect(ring.display != nil)
        clearance.clear(points: [CGPoint(x: 930, y: 648)])
        #expect(ring.display == nil)

        // The bar keeps the square out of its way until the action's outcome.
        let point = CGPoint(x: 720, y: 850)
        clearance.clear(points: [point])
        #expect(bar.display?.keepOut.contains(OverlayClearance.boxes(for: [point])[0]) == true)
        bar.apply(.performed(.clickPoint(x: 720, y: 850), .ok))
        #expect(bar.display?.keepOut.isEmpty == true)
    }

    @Test("Kit's side: when `clear(points:)` returns, the overlay on the point is already out")
    func kitSide() async {
        let scheduler = ManualScheduler()
        let cursor = CursorModel(scheduler: scheduler)
        cursor.mode = .dryRun
        cursor.screens = [CGRect(x: 0, y: 0, width: 1440, height: 900)]
        let clearance = OverlayClearance()
        clearance.add(cursor)
        let member = RecordingMember()
        clearance.add(member)
        cursor.apply(.willPerform(.press(1), frame: CGRect(x: 200, y: 200, width: 80, height: 24)))
        guard let frame = cursor.display?.frame else {
            Issue.record("no cursor")
            return
        }
        let overlays: any OverlayClearing = SessionOverlayClearing(clearance: clearance)
        await overlays.clear(points: [CGPoint(x: frame.midX, y: frame.midY)])
        #expect(cursor.display == nil)
        #expect(member.calls.count == 1)
    }
}
