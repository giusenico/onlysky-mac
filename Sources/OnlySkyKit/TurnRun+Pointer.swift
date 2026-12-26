// OnlySkyKit — pointer gestures (`click X Y [right|middle] [double|triple] [mods]`, `drag … to …`, `stroke …`, `move X Y`):
// what lies under their points, and the app's overlays cleared before every live hit-test.
//
// A point the table does not identify is hit-tested live, as for `click x y`: the control found is what the
// gate judges and what the platform must still find there when it acts. A drag is always judged and
// performed on its two live ends (Platform's four-argument `perform`): the dragged item is the target, the
// element under the drop point (with the actionable containers around it and the window's title) is the
// drop target (`TurnRun+Drop.swift`). A stroke is a drag that takes its own way; with one point (press and
// hold) it is a click. A hover is hit-tested only to name what it points at.
//
// OnlySky's own cursor or bar under a point makes the platform refuse the action, and the app moves its cursor
// to the target on `willPerform`. So before each live hit-test Kit triggers (judging, the re-check after an
// approval, and the action itself) it asks the app to clear the points the platform will hit-test, waiting
// at most `SessionTiming.overlayClearTimeoutMs`.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore

extension TurnRun {
    /// Coordinate actions: hit-tested on the screen as it is now (a fresh table first), judged on the control
    /// under the point, compared by app only after a screenshot.
    static func isPointAction(_ action: Action) -> Bool {
        switch action {
        case .clickPoint, .pointerClick, .drag, .stroke, .movePointer: return true
        default: return false
        }
    }

    /// Where a coordinate action lands (a drag, a stroke: where it starts); nil for other actions.
    static func point(of action: Action) -> CGPoint? {
        switch action {
        case .clickPoint(let x, let y), .pointerClick(let x, let y, _, _, _), .movePointer(let x, let y):
            return CGPoint(x: x, y: y)
        case .drag(let fromX, let fromY, _, _, _):
            return CGPoint(x: fromX, y: fromY)
        case .stroke(let points, _, _, _):
            return points.first.map { CGPoint(x: $0.x, y: $0.y) }
        default:
            return nil
        }
    }

    /// Where a drag, or a stroke that goes somewhere, ends; nil for other actions.
    static func dropPoint(of action: Action) -> CGPoint? {
        switch action {
        case .drag(_, _, let toX, let toY, _): return CGPoint(x: toX, y: toY)
        case .stroke(let points, _, _, _) where points.count > 1: return points.last.map { CGPoint(x: $0.x, y: $0.y) }
        default: return nil
        }
    }

    /// Clicks the platform checks against the live control judged when the table does not identify the
    /// point (`PointCheck`); a hover is only named, never checked.
    static func checksPoint(_ action: Action) -> Bool {
        switch action {
        case .clickPoint, .pointerClick: return true
        case .stroke: return dropPoint(of: action) == nil
        default: return false
        }
    }

    /// Asks the app to clear its overlays from the points the platform will hit-test for `action` on `table`,
    /// and waits for it at most `overlayClearTimeoutMs` (real time). Nothing without overlays, without a
    /// hit-testing actor, or when the action hit-tests no point.
    func clearOverlays(for action: Action, table: UISnapshot?) async {
        guard let overlays = deps.overlays, let tester = deps.actor as? any PointHitTesting else { return }
        let points = await tester.hitTestPoints(for: action, snapshot: table)
        guard !points.isEmpty, !isCancelled else { return }
        // Off the screen with the rest: from here on a number is not to be said.
        session.numbersGiveWay()
        let bound = max(0, timing.overlayClearTimeoutMs)
        _ = await awaitUnlessCancelled(fallback: false, racing: {
            try? await Task.sleep(for: .milliseconds(bound))
            return Task.isCancelled ? nil : false
        }) {
            await overlays.clear(points: points)
            return true
        }
    }

    enum PointLookup {
        case ready
        case stopped
    }

    /// For a coordinate action on the live table: the control under its point(s) by live hit-test where the
    /// table does not identify it (a drag: both ends, always live), setting `target`, `pointCheck` and
    /// `dropCheck`. The overlays are cleared once before the hit-tests.
    func lookUpPoints(_ action: Action, target: inout UIElement?) async -> PointLookup {
        guard snapshotIsLive, Self.isPointAction(action), let tester = deps.actor as? any PointHitTesting,
              let point = Self.point(of: action) else { return .ready }
        if let drop = Self.dropPoint(of: action) {
            await clearOverlays(for: action, table: snapshot)
            guard !isCancelled else { return .stopped }
            let start = await tester.liveElement(at: point)
            guard !isCancelled else { return .stopped }
            let end = await readDrop(at: drop, in: snapshot, with: tester)
            guard !isCancelled else { return .stopped }
            pointCheck = PointCheck(expected: start)
            dropCheck = end
            target = start ?? identified(TargetResolver.hitTest(at: point, in: snapshot))
            return .ready
        }
        guard judgesWhatIsOnTop || !ClickTarget.identifies(target) else { return .ready }
        await clearOverlays(for: action, table: snapshot)
        guard !isCancelled else { return .stopped }
        let live = await tester.liveElement(at: point)
        guard !isCancelled else { return .stopped }
        if Self.checksPoint(action) { pointCheck = PointCheck(expected: live) }
        if let live { target = live }
        return .ready
    }

    /// `element` when it identifies a point (`ClickTarget`), else nil: a drag's end with only a container
    /// under it is an unidentified end for the gate.
    func identified(_ element: UIElement?) -> UIElement? {
        ClickTarget.identifies(element) ? element : nil
    }

    /// The drop target the gate judges: the element under the drop point, the labels of the actionable
    /// containers around the point and then the window's title (a drop into an open Trash window), and the
    /// frontmost app when something of it is known there (another app's window describes itself: `readDrop`).
    func dropTarget(at point: CGPoint, element: UIElement?, in table: UISnapshot) -> GateDropTarget {
        var labels = Self.containerLabels(at: point, excluding: element, in: table)
        if let title = table.windowTitle.flatMap(Self.gateText), !labels.contains(title) { labels.append(title) }
        let known = element != nil || TargetResolver.hitTest(at: point, in: table) != nil
        return GateDropTarget(
            element: element, appName: known ? table.appName : nil, bundleID: known ? table.bundleID : nil,
            containerLabels: labels
        )
    }

    /// After an approval, a drag on the fresh table: the same window, and at each end the same control as
    /// judged (by live hit-test), or nothing identifiable before and after. The overlays are cleared first.
    /// Nil: changed. Otherwise the dragged item, with `pointCheck` and `dropCheck` from the fresh hit-tests.
    func revalidateDrag(_ action: Action, approved: UIElement?, approvedIn: UISnapshot, in fresh: UISnapshot) async -> UIElement?? {
        guard fresh.windowTitle == approvedIn.windowTitle, let start = Self.point(of: action), let drop = Self.dropPoint(of: action),
              let tester = deps.actor as? any PointHitTesting else { return nil }
        await clearOverlays(for: action, table: fresh)
        guard !isCancelled else { return nil }
        let liveStart = await tester.liveElement(at: start)
        guard !isCancelled else { return nil }
        let end = await readDrop(at: drop, in: fresh, with: tester)
        guard !isCancelled else { return nil }
        let item = liveStart ?? identified(TargetResolver.hitTest(at: start, in: fresh))
        guard TargetResolver.samePointTarget(approved: approved, current: item, of: approvedIn, in: fresh),
              dropCheck?.isSame(as: end, of: approvedIn, in: fresh) == true else { return nil }
        pointCheck = PointCheck(expected: liveStart)
        dropCheck = end
        return .some(item)
    }
}
