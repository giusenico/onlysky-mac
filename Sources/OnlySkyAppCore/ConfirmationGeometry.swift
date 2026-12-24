// OnlySkyAppCore — where the confirmation's target is highlighted and where the approval panel goes.
//
// Inputs are the contract's top-left frame (main display at 0,0, y down) and AppKit screen frames
// (bottom-left, y up); outputs are AppKit points. The panel goes on the screen that holds the target, at its
// usual spot unless that covers the target (and its ring), else on the nearest side that leaves it visible.
import CoreGraphics
import Foundation

public enum ConfirmationGeometry {
    /// Room the pending ring takes outside the highlighted frame.
    public static var ringOutset: CGFloat {
        RingDisplay.gap + RingDisplay.thickness(.awaitingConfirmation)
    }

    /// The screen (index into `screens`, AppKit frames) holding most of the target; nil without a usable
    /// frame or when it lies on no screen.
    public static func screenIndex(forTopLeft frame: CGRect?, mainScreenHeight: CGFloat, screens: [CGRect]) -> Int? {
        guard let frame, OverlayGeometry.isUsable(frame) else { return nil }
        let rect = ScreenGeometry.appKitRect(fromTopLeft: frame, mainScreenHeight: mainScreenHeight)
        return ScreenGeometry.bestScreenIndex(for: rect, screens: screens)
    }

    /// The rect (AppKit points) to draw the pending ring around: the target clamped to its screen, inset by
    /// `outset` so the whole ring lies on that screen. When only a sliver inside that margin is on screen,
    /// the on-screen part. nil without a frame or when it is on no screen.
    public static func highlight(forTopLeft frame: CGRect?, mainScreenHeight: CGFloat, screens: [CGRect], outset: CGFloat) -> CGRect? {
        guard let frame, let index = screenIndex(forTopLeft: frame, mainScreenHeight: mainScreenHeight, screens: screens) else {
            return nil
        }
        let target = ScreenGeometry.appKitRect(fromTopLeft: frame, mainScreenHeight: mainScreenHeight)
        let screen = screens[index]
        let clamped = target.intersection(screen.insetBy(dx: outset, dy: outset))
        if !clamped.isNull, OverlayGeometry.isUsable(clamped) { return clamped }
        let visible = target.intersection(screen)
        return !visible.isNull && OverlayGeometry.isUsable(visible) ? visible : nil
    }

    /// The approval panel's origin inside `visibleFrame`: the usual spot (centred, 62% up) unless it covers
    /// `avoiding` grown by `margin`; then the closest of above / below / right / left of it that covers
    /// nothing; with no free spot, the one that covers the least. Always inside `visibleFrame` (top edge kept
    /// visible when the panel is taller).
    public static func panelOrigin(panelSize: CGSize, visibleFrame: CGRect, avoiding: CGRect?, margin: CGFloat) -> CGPoint {
        func clamp(_ point: CGPoint) -> CGPoint {
            let maxX = visibleFrame.maxX - panelSize.width
            let maxY = visibleFrame.maxY - panelSize.height
            let x = maxX < visibleFrame.minX ? visibleFrame.minX : min(max(point.x, visibleFrame.minX), maxX)
            let y = maxY < visibleFrame.minY ? maxY : min(max(point.y, visibleFrame.minY), maxY)
            return CGPoint(x: x, y: y)
        }
        let usual = clamp(CGPoint(
            x: visibleFrame.midX - panelSize.width / 2,
            y: visibleFrame.minY + visibleFrame.height * 0.62 - panelSize.height / 2
        ))
        guard let avoiding, OverlayGeometry.isUsable(avoiding) else { return usual }
        let keepOut = avoiding.insetBy(dx: -margin, dy: -margin)
        func covered(_ origin: CGPoint) -> CGFloat {
            let overlap = CGRect(origin: origin, size: panelSize).intersection(keepOut)
            return overlap.isNull ? 0 : max(0, overlap.width) * max(0, overlap.height)
        }
        guard covered(usual) > 0 else { return usual }
        let candidates = [
            CGPoint(x: usual.x, y: keepOut.maxY),                       // above
            CGPoint(x: usual.x, y: keepOut.minY - panelSize.height),    // below
            CGPoint(x: keepOut.maxX, y: usual.y),                       // right
            CGPoint(x: keepOut.minX - panelSize.width, y: usual.y),     // left
        ].map(clamp)
        func distance(_ point: CGPoint) -> CGFloat { hypot(point.x - usual.x, point.y - usual.y) }
        if let free = candidates.filter({ covered($0) == 0 }).min(by: { distance($0) < distance($1) }) {
            return free
        }
        return ([usual] + candidates).min(by: { covered($0) < covered($1) }) ?? usual
    }
}
