// OnlySkyAppCore — what OnlySky's drawn cursor looks like (dry-run and Guida): a kite in the sky's blue with a white edge
// and a soft shadow, clearly not the system's arrow, its tip `CursorGeometry.tipInset` from the window's corner next to the
// target (mirrored per `CursorCorner`, so it always points at the target). Everything stays inside the window.
// Hidden from Accessibility; nothing in it is interactive.
import SwiftUI

public struct CursorView: View {
    let corner: CursorCorner

    @Environment(\.colorSchemeContrast) private var contrast

    public init(corner: CursorCorner) {
        self.corner = corner
    }

    public var body: some View {
        let kite = CursorArrow(corner: corner)
        kite
            .fill(LinearGradient(
                colors: contrast == .increased ? [SkyColor.noteBottom, SkyColor.noteBottom] : [SkyColor.skyBright, SkyColor.skyDeep],
                startPoint: corner.mirrorsVertically ? .bottom : .top, endPoint: corner.mirrorsVertically ? .top : .bottom
            ))
            .overlay(kite.stroke(Color.white, style: StrokeStyle(lineWidth: 1.75, lineJoin: .round)))
            .shadow(color: .black.opacity(0.32), radius: 1.75, x: 0, y: 1)
            .frame(width: CursorGeometry.windowSize.width, height: CursorGeometry.windowSize.height)
            // As in its window: nothing is drawn outside it.
            .clipped()
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

/// The kite, drawn pointing up-left with its tip at the inset corner, mirrored per corner.
struct CursorArrow: Shape {
    let corner: CursorCorner

    /// Its outline (tip at 0,0), in points before `scale`: two wings and the notch between them.
    static let outline: [CGPoint] = [
        CGPoint(x: 0, y: 0), CGPoint(x: 4.9, y: 16.4), CGPoint(x: 8.3, y: 8.3), CGPoint(x: 16.4, y: 4.9),
    ]
    static let scale: CGFloat = 1.35
    /// The wings' roundness, in points after `scale`; the tip stays sharp.
    static let roundness: CGFloat = 1.8

    static func tip(in rect: CGRect, corner: CursorCorner) -> CGPoint {
        place(.zero, in: rect, corner: corner)
    }

    private static func place(_ point: CGPoint, in rect: CGRect, corner: CursorCorner) -> CGPoint {
        let inset = CursorGeometry.tipInset
        let x = inset + point.x * scale
        let y = inset + point.y * scale
        return CGPoint(
            x: corner.mirrorsHorizontally ? rect.maxX - x : rect.minX + x,
            y: corner.mirrorsVertically ? rect.maxY - y : rect.minY + y
        )
    }

    func path(in rect: CGRect) -> Path {
        Self.rounded(Self.outline.map { Self.place($0, in: rect, corner: corner) }, radius: Self.roundness)
    }

    /// The closed outline with every corner but the first (the tip) rounded.
    static func rounded(_ points: [CGPoint], radius: CGFloat) -> Path {
        var path = Path()
        guard let tip = points.first, points.count > 2 else { return path }
        path.move(to: tip)
        for index in points.indices.dropFirst() {
            path.addArc(tangent1End: points[index], tangent2End: points[(index + 1) % points.count], radius: radius)
        }
        path.closeSubpath()
        return path
    }
}
