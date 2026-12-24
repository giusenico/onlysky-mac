// OnlySkyAppCore — geometry of the overlays. The platform layer hit-tests the click point (the element's
// centre) before every click, so no OnlySky window may cover it: the ring is drawn as four thin strips
// *outside* the target's frame, and the bar steps aside when the target comes close to it.
import CoreGraphics
import Foundation

public enum ScreenGeometry {
    /// Contract frames are top-left-origin screen points (main display at 0,0); AppKit's are
    /// bottom-left-origin, measured from the bottom of the main (menu-bar) screen.
    public static func appKitRect(fromTopLeft rect: CGRect, mainScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: mainScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// The inverse (the flip is its own inverse): an AppKit rect, such as a screen's frame, in contract points.
    public static func topLeftRect(fromAppKit rect: CGRect, mainScreenHeight: CGFloat) -> CGRect {
        appKitRect(fromTopLeft: rect, mainScreenHeight: mainScreenHeight)
    }

    /// The screen (index into `screens`, same coordinate space as `rect`) holding the largest part of
    /// `rect`; nil when `rect` is unusable or on no screen.
    public static func bestScreenIndex(for rect: CGRect, screens: [CGRect]) -> Int? {
        guard OverlayGeometry.isUsable(rect) else { return nil }
        let areas = screens.enumerated().map { index, screen -> (Int, CGFloat) in
            let overlap = screen.intersection(rect)
            return (index, overlap.isNull ? 0 : overlap.width * overlap.height)
        }
        guard let best = areas.max(by: { $0.1 < $1.1 }), best.1 > 0 else { return nil }
        return best.0
    }
}

/// Focus after the approval panel closes.
public enum ApprovalFocus {
    /// Re-activate the app that was frontmost before the panel only when focus would not come back by
    /// itself: another app is now frontmost (or none), or OnlySky itself became active.
    public static func needsReactivation(previousPID: Int32?, frontmostPID: Int32?, ownAppActive: Bool) -> Bool {
        guard let previousPID else { return false }
        return ownAppActive || frontmostPID != previousPID
    }
}

public enum OverlayGeometry {
    /// Finite, positive width and height.
    public static func isUsable(_ rect: CGRect) -> Bool {
        let values = [rect.origin.x, rect.origin.y, rect.size.width, rect.size.height]
        return values.allSatisfy(\.isFinite) && rect.size.width > 0 && rect.size.height > 0
    }

    /// Top, bottom, left and right strips, `gap` points away from `target` and `thickness` points thick.
    /// None intersects `target`; together they enclose it.
    public static func ringStrips(around target: CGRect, thickness: CGFloat, gap: CGFloat) -> [CGRect] {
        let outer = target.insetBy(dx: -(gap + thickness), dy: -(gap + thickness))
        let inner = target.insetBy(dx: -gap, dy: -gap)
        return [
            CGRect(x: outer.minX, y: inner.maxY, width: outer.width, height: thickness),
            CGRect(x: outer.minX, y: outer.minY, width: outer.width, height: thickness),
            CGRect(x: outer.minX, y: inner.minY, width: thickness, height: inner.height),
            CGRect(x: inner.maxX, y: inner.minY, width: thickness, height: inner.height),
        ]
    }

    /// Whether `target`, grown by `margin`, touches `overlay` (same coordinate space).
    public static func overlaps(_ overlay: CGRect, _ target: CGRect, margin: CGFloat) -> Bool {
        guard isUsable(overlay), isUsable(target) else { return false }
        return overlay.intersects(target.insetBy(dx: -margin, dy: -margin))
    }
}
