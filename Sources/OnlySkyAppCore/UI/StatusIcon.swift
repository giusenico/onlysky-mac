// OnlySkyAppCore — the menu-bar icon: OnlySky's cloud, drawn here as a template image (the menu bar colours it). An outlined
// cloud means OnlySky is free; a full one that it is busy with the owner's request. What is inside says with what:
//
//   ○ empty        pronto            ● voice bars   ascolto
//   ○ voice bars   in ascolto        ● three dots   penso
//   ○ three dots   in background     ● its pointer  agisco
//                                    ● «!»          in attesa di conferma
//
// The words (tooltip, VoiceOver, the menu's first line) stay `StatusPresentation`'s.
import AppKit
import OnlySkyContract
import OnlySkyKit

public enum StatusIcon {
    static let size = CGSize(width: 21, height: 16)

    enum Glyph: Equatable {
        case none, bars, dots, kite, exclamation
    }

    static func look(state: SessionState, continuousListening: Bool) -> (filled: Bool, glyph: Glyph) {
        switch state {
        case .idle: return (false, continuousListening ? .bars : .none)
        case .background: return (false, .dots)
        case .listening: return (true, .bars)
        case .thinking: return (true, .dots)
        case .acting: return (true, .kite)
        case .awaitingConfirmation: return (true, .exclamation)
        }
    }

    public static func image(state: SessionState, continuousListening: Bool) -> NSImage {
        let look = look(state: state, continuousListening: continuousListening)
        let image = NSImage(size: size, flipped: true) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            draw(filled: look.filled, glyph: look.glyph, in: bounds, context: context)
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func draw(filled: Bool, glyph: Glyph, in bounds: CGRect, context: CGContext) {
        let line: CGFloat = 1.4
        let width = bounds.width - 1
        let box = CGRect(x: bounds.minX + 0.5, y: bounds.midY - width / SkyCloud.aspect / 2, width: width, height: width / SkyCloud.aspect)
        context.setFillColor(.black)
        context.setStrokeColor(.black)
        // The glyph is cut out of a full cloud, drawn inside an outlined one.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        if filled {
            context.addPath(SkyCloud.cgPath(in: box))
            context.fillPath()
            context.setBlendMode(.destinationOut)
        } else {
            context.addPath(SkyCloud.cgPath(in: box.insetBy(dx: line / 2, dy: line / 2)))
            context.setLineWidth(line)
            context.setLineJoin(.round)
            context.strokePath()
        }
        // The room inside the cloud, a little below its middle.
        let centre = CGPoint(x: box.minX + box.width * 0.485, y: box.minY + box.height * 0.6)
        switch glyph {
        case .none: break
        case .bars:
            for (index, height) in (filled ? [3.4, 7.4, 5, 2.6] : [2.2, 5, 3.4, 1.8]).enumerated() {
                let bar = CGRect(x: centre.x + (CGFloat(index) - 1.5) * 2.6 - 0.7, y: centre.y - height / 2, width: 1.4, height: height)
                context.addPath(CGPath(roundedRect: bar, cornerWidth: 0.7, cornerHeight: 0.7, transform: nil))
            }
            context.fillPath()
        case .dots:
            for index in 0..<3 {
                context.fillEllipse(in: CGRect(x: centre.x + (CGFloat(index) - 1) * 3.4 - 1, y: centre.y - 1, width: 2, height: 2))
            }
        case .kite:
            let scale: CGFloat = 0.5
            let points = CursorArrow.outline.map { CGPoint(x: centre.x - 4.4 + $0.x * scale, y: centre.y - 4.6 + $0.y * scale) }
            context.addPath(CursorArrow.rounded(points, radius: 0.5).cgPath)
            context.fillPath()
        case .exclamation:
            context.addPath(CGPath(
                roundedRect: CGRect(x: centre.x - 0.9, y: centre.y - 4.6, width: 1.8, height: 5.4), cornerWidth: 0.9, cornerHeight: 0.9, transform: nil
            ))
            context.fillPath()
            context.fillEllipse(in: CGRect(x: centre.x - 1.05, y: centre.y + 1.9, width: 2.1, height: 2.1))
        }
        context.endTransparencyLayer()
    }
}
