// OnlySkyAppCore — the shapes that are OnlySky's own, drawn here (no image, no font): the cloud (orb, menu bar, app
// icon) and the kite (its pointer, `CursorArrow`).
import AppKit
import SwiftUI

/// The cloud: three puffs on a flat base, filling its rect (best about 1.5 times as wide as tall).
struct SkyCloud: Shape {
    static let aspect: CGFloat = 1.5

    func path(in rect: CGRect) -> Path {
        Path(Self.cgPath(in: rect))
    }

    /// The outline as one closed path (it can be stroked). `rect` in a y-down space.
    static func cgPath(in rect: CGRect) -> CGPath {
        // In a 150 × 100 box.
        func puff(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> CGPath {
            CGPath(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2), transform: nil)
        }
        let base = CGPath(roundedRect: CGRect(x: 0, y: 46, width: 150, height: 54), cornerWidth: 27, cornerHeight: 27, transform: nil)
        let whole = base.union(puff(62, 40, 40)).union(puff(107, 52, 29)).normalized()
        var fit = CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: rect.width / 150, y: rect.height / 100)
        return whole.copy(using: &fit) ?? whole
    }
}

/// Two or three rounded bars, for the voice.
struct SkyWave: View {
    /// Each bar's height, 0…1.
    let levels: [Double]
    let size: CGFloat

    static let count = 4
    /// How it stands when nothing moves.
    static let still: [Double] = [0.42, 0.95, 0.62, 0.34]

    /// Slow, never the same twice in a row, never flat: a calm movement, not a meter (the app has no voice level).
    static func levels(at time: TimeInterval) -> [Double] {
        (0..<count).map { index in
            let phase = Double(index) * 1.7
            let slow = sin(time * 2.6 + phase), quick = sin(time * 4.3 + phase * 1.9)
            return 0.58 + 0.27 * slow + 0.13 * quick
        }
    }

    var body: some View {
        HStack(spacing: size * 0.08) {
            ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                Capsule().frame(width: size * 0.09, height: max(size * 0.1, size * 0.52 * level))
            }
        }
    }
}
