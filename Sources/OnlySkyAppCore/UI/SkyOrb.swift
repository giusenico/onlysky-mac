// OnlySkyAppCore — the orb: OnlySky's presence and its state mark in one, a small round window on the sky. The hour says
// what is going on (`SkyHour`), the white shape inside says it again without colour: the cloud is OnlySky itself, at rest
// or speaking; clouds passing by while it thinks; the voice's bars while it listens; its pointer while it acts.
//
// It moves only while OnlySky listens or thinks, and only when asked to (`animates`: the window is up and Reduce Motion is
// off). Every other state is a still picture: no clock runs.
import SwiftUI

struct SkyOrb: View {
    let mark: BarContent.Mark
    var size: CGFloat = SkySize.orb
    var animates = false
    /// For still pictures: this moment of the movement.
    var frozen: TimeInterval?

    @Environment(\.colorSchemeContrast) private var contrast

    static func moves(_ mark: BarContent.Mark) -> Bool { mark == .listening || mark == .thinking }

    var body: some View {
        let hour = SkyHour(mark)
        TimelineView(.animation(minimumInterval: SkyMotion.orbFrameInterval, paused: !(animates && Self.moves(mark)))) { context in
            ZStack {
                Circle().fill(LinearGradient(
                    stops: zip(hour.colors, [0, 0.52, 1]).map { Gradient.Stop(color: $0, location: contrast == .increased ? $1 * 1.6 : $1) },
                    startPoint: .top, endPoint: .bottom
                ))
                // The sun's side.
                Circle().fill(RadialGradient(
                    colors: [.white.opacity(0.34), .white.opacity(0)], center: UnitPoint(x: 0.28, y: 0.1), startRadius: 0, endRadius: size * 0.62
                ))
                glyph(at: animates && Self.moves(mark) ? context.date.timeIntervalSinceReferenceDate : frozen)
                    .foregroundStyle(.white)
                Circle().strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: max(0.5, size / 40)
                )
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
        }
        .animation(animates ? SkyMotion.hour : nil, value: mark)
        .frame(width: size, height: size)
    }

    @ViewBuilder
    private func glyph(at time: TimeInterval?) -> some View {
        switch mark {
        case .resting, .reply:
            cloud(width: 0.62).offset(y: size * 0.03)
        case .listening:
            SkyWave(levels: time.map(SkyWave.levels(at:)) ?? SkyWave.still, size: size)
        case .thinking:
            passingClouds(at: time ?? SkyMotion.cloudCrossing * 0.46)
        case .acting:
            Kite().frame(width: size * 0.4, height: size * 0.44).offset(x: size * 0.02, y: size * 0.02)
        case .question: symbol("questionmark", 0.5)
        case .awaiting: symbol("exclamationmark.shield.fill", 0.5)
        case .warning: symbol("exclamationmark", 0.5)
        case .error: symbol("xmark", 0.42)
        case .done: symbol("checkmark", 0.44)
        case .background: symbol("clock", 0.5)
        case .paused: symbol("pause.fill", 0.46)
        case .ignored: symbol("ear", 0.46)
        case .yourTurn: symbol("hand.point.up.left.fill", 0.46)
        case .dictating: symbol("pencil.line", 0.46)
        }
    }

    private func symbol(_ name: String, _ scale: CGFloat) -> some View {
        Image(systemName: name).font(.system(size: size * scale, weight: .bold))
    }

    private func cloud(width: CGFloat) -> some View {
        SkyCloud().frame(width: size * width, height: size * width / SkyCloud.aspect)
    }

    /// Two clouds crossing the window, the far one smaller, fainter and slower. Each comes back in from the left.
    private func passingClouds(at time: TimeInterval) -> some View {
        func offset(_ period: TimeInterval, _ start: Double) -> CGFloat {
            let done = (time / period + start).truncatingRemainder(dividingBy: 1)
            return size * (CGFloat(done) * 1.9 - 0.95)
        }
        return ZStack {
            cloud(width: 0.4).opacity(0.6).offset(x: offset(SkyMotion.cloudCrossing * 1.6, 0.42), y: -size * 0.17)
            cloud(width: 0.56).offset(x: offset(SkyMotion.cloudCrossing, 0), y: size * 0.12)
        }
    }
}

/// OnlySky's pointer, as a mark (upright, pointing up-left, filling its rect).
struct Kite: Shape {
    func path(in rect: CGRect) -> Path {
        let outline = CursorArrow.outline
        let width = outline.map(\.x).max() ?? 1, height = outline.map(\.y).max() ?? 1
        let scale = min(rect.width / width, rect.height / height)
        return CursorArrow.rounded(outline.map { CGPoint(x: rect.minX + $0.x * scale, y: rect.minY + $0.y * scale) }, radius: 1.2 * scale)
    }
}
