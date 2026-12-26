// OnlySkyKit — where a drag or a stroke ends: in the app in front, read as a click's point is, or on another app's window, which that app
// describes (`DropPlace`). The gate judges it with its app and its window, and the platform must find it there again.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform

extension TurnRun {
    /// What lies at the drop point: by live hit-test, in the app in front also by its table.
    func readDrop(at point: CGPoint, in table: UISnapshot, with tester: any PointHitTesting) async -> DropCheck {
        switch await tester.dropPlace(at: point) {
        case .refused:
            return DropCheck(expected: nil, target: GateDropTarget(element: nil), isRefused: true)
        case .otherApp(let spot):
            return DropCheck(on: spot)
        case .inFront:
            let live = isCancelled ? nil : await tester.liveElement(at: point)
            let element = live ?? identified(TargetResolver.hitTest(at: point, in: table))
            return DropCheck(expected: live, target: dropTarget(at: point, element: element, in: table))
        }
    }

    /// A drop on an app where an unknown point always asks, whichever is in front.
    static func dropForcesConfirmation(_ policy: SafetyPolicy, _ drop: GateDropTarget, context: GateContext) -> Bool {
        guard let bundleID = drop.bundleID else { return false }
        // Within one app the point it starts from was judged with the pane it is in.
        if SafetyPolicy.matches(bundleID, anyOf: [context.bundleID]), SafetyGate.showsHarmlessPane(context) { return false }
        return SafetyPolicy.matches(bundleID, anyOf: policy.sensitiveBundleIDs) || isTerminalApp(bundleID: bundleID, appName: drop.appName ?? "")
    }

    /// The other app whose window is at `point`, for the planner's own panel. OnlySky's cursor may be what is on top there.
    func otherApp(at point: CGPoint) async -> DropSpot? {
        guard let tester = deps.actor as? any PointHitTesting else { return nil }
        var place = await tester.dropPlace(at: point)
        if place == .refused, !isCancelled {
            await clearOverlays(for: .clickPoint(x: Int(point.x.rounded()), y: Int(point.y.rounded())), table: snapshot)
            place = await tester.dropPlace(at: point)
        }
        guard case .otherApp(let spot) = place else { return nil }
        return spot
    }

    /// Why the gate would ask about a drop there, for the planner's own panel; what is dragged is not known yet.
    func gateJudgement(ofDropOn spot: DropSpot, at point: CGPoint) async -> (reason: String, code: String, isSaid: Bool)? {
        dropCheck = DropCheck(on: spot)
        defer { dropCheck = nil }
        let (x, y) = (Int(point.x.rounded()), Int(point.y.rounded()))
        let judged = await evaluateDeterministically(.drag(fromX: x, fromY: y, toX: x, toY: y, modifiers: []), target: nil)
        guard case .confirm(let reason) = judged.verdict, judged.code != GateReasonCode.dragUnidentifiedEnd.rawValue else { return nil }
        return (reason, judged.code, false)
    }
}

/// What a drag must still find under its drop point when it runs (`expected`: the live element judged, nil
/// when nothing identifiable), and the drop target the gate judged (`target`).
struct DropCheck: Equatable, Sendable {
    let expected: UIElement?
    let target: GateDropTarget
    /// In another app than the one in front: where the platform must find it.
    var spot: DropSpot?
    /// An excluded app, or a window that is no app's to drop on.
    var isRefused = false
}

extension DropCheck {
    init(on spot: DropSpot) {
        self.init(
            expected: spot.element,
            target: GateDropTarget(
                element: spot.element, appName: spot.appName, bundleID: spot.bundleID, containerLabels: spot.containerLabels.compactMap(TurnRun.gateText)
            ),
            spot: spot
        )
    }

    /// The other app's name, for people. The Dock is none to them: the Trash is the Trash.
    var appName: String? { spot.flatMap { $0.bundleID == "com.apple.dock" ? nil : $0.appName } }

    /// The same place: in the same window of the same app, the same control, or nothing identifiable before and after. `old`, `new`: the tables
    /// of the app in front.
    func isSame(as other: DropCheck, of old: UISnapshot, in new: UISnapshot) -> Bool {
        !isRefused && !other.isRefused && spot?.pid == other.spot?.pid && spot?.bundleID == other.spot?.bundleID
            && spot?.windowTitle == other.spot?.windowTitle
            && TargetResolver.samePointTarget(approved: target.element, current: other.target.element, of: spot == nil ? old : nil, in: spot == nil ? new : nil)
    }
}
