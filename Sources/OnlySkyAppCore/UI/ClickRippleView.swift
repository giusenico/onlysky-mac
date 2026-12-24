// OnlySkyAppCore — what the click's ripple looks like (`ClickRippleModel`): rings in the sky's blue with a thin white
// edge, so they show on any background, spreading from the point, thinning and fading, over a breath of light where the
// click fell; one ring per click, 0.12 s apart; for a right click also a small menu mark, up and to the right, clear of the pointer. With Reduce Motion the
// rings stand still, one inside the other, and only fade. Everything stays inside the window. Hidden from
// Accessibility; nothing in it is interactive.
import OnlySkyContract
import SwiftUI

public struct ClickRippleView: View {
    static let lineWidth: CGFloat = 2.5
    /// The right click's mark, in the window.
    static let menuMark = CGRect(x: ClickRippleDisplay.side / 2 + 10, y: ClickRippleDisplay.side / 2 - 20, width: 13, height: 11)

    let clicks: Int
    let button: MouseButton
    let reduceMotion: Bool
    /// When it started; nil draws nothing (the window is out).
    let start: Date?
    /// For still previews: the ripple at this point of its time (0…1).
    let frozen: Double?

    public init(display: ClickRippleDisplay?, start: Date?, reduceMotion: Bool, frozen: Double? = nil) {
        clicks = display?.clicks ?? 1
        button = display?.button ?? .left
        self.start = display == nil ? nil : start
        self.reduceMotion = reduceMotion
        self.frozen = frozen
    }

    struct Ring: Equatable {
        let radius: CGFloat
        let opacity: Double
    }

    /// The rings to draw at `progress` (0…1) of the whole ripple's time.
    static func rings(progress: Double, clicks: Int, reduceMotion: Bool) -> [Ring] {
        let count = min(3, max(1, clicks))
        if reduceMotion {
            return (0..<count).map { Ring(radius: 13 + 7 * CGFloat($0), opacity: 0.95 * (1 - progress)) }
        }
        let elapsed = progress * ClickRippleDisplay.duration(clicks: count)
        return (0..<count).compactMap { index in
            let own = (elapsed - ClickRippleDisplay.extraClickDuration * Double(index)) / ClickRippleDisplay.rippleDuration
            guard own >= 0 else { return nil }
            let done = min(1, own)
            return Ring(radius: 7 + 22 * done, opacity: 0.95 * (1 - done))
        }
    }

    public var body: some View {
        Group {
            if let frozen {
                drawing(progress: frozen)
            } else if let start {
                TimelineView(.animation) { context in
                    drawing(progress: min(1, max(0, context.date.timeIntervalSince(start) / ClickRippleDisplay.duration(clicks: clicks))))
                }
            } else {
                Color.clear
            }
        }
        .frame(width: ClickRippleDisplay.side, height: ClickRippleDisplay.side)
        .clipped()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func drawing(progress: Double) -> some View {
        ZStack {
            ForEach(Array(Self.rings(progress: progress, clicks: clicks, reduceMotion: reduceMotion).enumerated()), id: \.offset) { _, ring in
                // Thinner as it spreads (at rest, with Reduce Motion, always full).
                let width = reduceMotion ? Self.lineWidth : Self.lineWidth * (0.6 + 0.4 * ring.opacity)
                ZStack {
                    Circle().fill(SkyColor.skyBright.opacity(0.22))
                    Circle().stroke(Color.white.opacity(0.9), lineWidth: width + 1.5)
                    Circle().stroke(
                        LinearGradient(colors: [SkyColor.skyBright, SkyColor.skyDeep], startPoint: .top, endPoint: .bottom), lineWidth: width
                    )
                }
                .frame(width: ring.radius * 2, height: ring.radius * 2)
                .opacity(ring.opacity)
            }
            if button == .right {
                MenuMark()
                    .frame(width: Self.menuMark.width, height: Self.menuMark.height)
                    .position(x: Self.menuMark.midX, y: Self.menuMark.midY)
                    .opacity(min(1, 2 * (1 - progress)))
            }
        }
        .frame(width: ClickRippleDisplay.side, height: ClickRippleDisplay.side)
    }
}

/// A tiny menu: a rounded square with two lines.
private struct MenuMark: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2.5).fill(SkyColor.skyDeep)
            RoundedRectangle(cornerRadius: 2.5).stroke(Color.white, lineWidth: 1)
            MenuMarkLines().stroke(Color.white, style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        }
    }
}

private struct MenuMarkLines: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for fraction in [0.36, 0.64] {
            let y = rect.minY + rect.height * fraction
            path.move(to: CGPoint(x: rect.minX + 3, y: y))
            path.addLine(to: CGPoint(x: rect.maxX - 3, y: y))
        }
        return path
    }
}
