// OnlySkyAppCore — what OnlySky's pieces are made of: the floating slab (`skySurface`), the raised group inside a window
// (`skyCard`), a round symbol (`SkyDot`) and the section title it leads, and the drawn key (`SkyKeycap`).
//
// The slab is the system's regular material under its own colour at 86%: the background shows as a hint of colour, never
// as something to read through. Reduce Transparency and Increase Contrast make it solid, and Increase Contrast
// also draws a strong border. The window server draws the shadow (the bar's window is exactly the bar).
import SwiftUI

struct SkySurface<S: InsettableShape>: ViewModifier {
    let shape: S
    /// The hour whose light falls on the slab's leading side; nil for none.
    var hour: SkyHour?
    /// OnlySky waits for an answer: the rim takes the sky's colour.
    var asks = false

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content
            .background { ground }
            .overlay { rim.allowsHitTesting(false) }
    }

    private var highContrast: Bool { contrast == .increased }

    private var ground: some View {
        ZStack {
            if reduceTransparency || highContrast {
                shape.fill(SkyColor.slab)
            } else {
                shape.fill(.regularMaterial)
                shape.fill(SkyColor.slab.opacity(SkyOpacity.slabVeil))
            }
            if let hour, !highContrast {
                shape.fill(RadialGradient(
                    colors: [hour.light.opacity(SkyOpacity.glow), hour.light.opacity(0)],
                    center: UnitPoint(x: 0, y: 0), startRadius: 0, endRadius: 220
                ))
            }
        }
    }

    @ViewBuilder
    private var rim: some View {
        if highContrast {
            shape.strokeBorder(asks ? SkyColor.accent : SkyColor.text.opacity(SkyOpacity.hairlineContrast), lineWidth: asks ? 2.5 : 1.5)
        } else if asks {
            shape.strokeBorder(
                LinearGradient(colors: [SkyHour.day.colors[1], SkyHour.day.colors[2]], startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 1.5
            )
        } else {
            // A line of shade outside, a line of light inside: the slab has an edge on any background.
            shape.strokeBorder(Color.black.opacity(scheme == .dark ? 0.55 : 0.1), lineWidth: 0.5)
            shape.inset(by: 0.5).strokeBorder(
                LinearGradient(
                    colors: scheme == .dark ? [.white.opacity(0.26), .white.opacity(0.07)] : [.white, .white.opacity(0.4)],
                    startPoint: .top, endPoint: .bottom
                ),
                lineWidth: 1
            )
        }
    }
}

extension View {
    func skySurface(_ shape: some InsettableShape, hour: SkyHour? = nil, asks: Bool = false) -> some View {
        modifier(SkySurface(shape: shape, hour: hour, asks: asks))
    }

    /// A raised group inside one of OnlySky's windows.
    func skyCard(padding: CGFloat = SkySpace.l) -> some View {
        modifier(SkyCard(padding: padding))
    }
}

private struct SkyCard: ViewModifier {
    let padding: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: SkyRadius.card, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(SkyColor.card, in: shape)
            .overlay(shape.strokeBorder(
                SkyColor.text.opacity(contrast == .increased ? SkyOpacity.hairlineContrast : SkyOpacity.hairline * 0.7), lineWidth: contrast == .increased ? 1 : 0.5
            ))
    }
}

/// A small round piece of sky with a symbol, in front of a title or a row. Decoration: the words say it all.
struct SkyDot: View {
    let symbol: String
    var hour = SkyHour.day
    var size = SkySize.dot

    var body: some View {
        Circle()
            .fill(LinearGradient(colors: [hour.colors[0], hour.colors[1]], startPoint: .top, endPoint: .bottom))
            .overlay {
                Image(systemName: symbol).font(.system(size: size * 0.48, weight: .semibold)).foregroundStyle(.white)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// A section's title with its round symbol.
struct SkySectionTitle: View {
    let title: String
    let symbol: String

    init(_ title: String, symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    var body: some View {
        HStack(spacing: SkySpace.s) {
            SkyDot(symbol: symbol)
            Text(title).font(SkyType.heading).foregroundStyle(SkyColor.text)
        }
    }
}

/// A key as it looks on the keyboard. `isFilled`: the stronger of the two looks.
struct SkyKeycap: View {
    let label: String
    var isFilled = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SkyRadius.keycap, style: .continuous)
        Text(verbatim: label)
            .font(SkyType.keycap)
            .foregroundStyle(isFilled ? SkyColor.window : SkyColor.text)
            .padding(.horizontal, 7)
            .frame(minWidth: 24, minHeight: 22)
            .background(isFilled ? AnyShapeStyle(SkyColor.text) : AnyShapeStyle(SkyColor.card), in: shape)
            .overlay(shape.strokeBorder(SkyColor.text.opacity(isFilled ? 0 : 0.35), lineWidth: 1))
    }
}
