// OnlySkyAppCore — the board's boxes and arrows, drawn. The same code draws the window and the picture that is copied
// or saved, at any scale: words stay sharp because they are drawn, not shrunk.
//
// Each kind has a shape of its own as well as a colour: a step is a rounded card, a beginning or an end a piece of sky, a choice has
// points at its sides, a thing has square corners and a band, a remark is a sheet with a folded corner. Text reads at 4.5:1 or more on
// each of them in every look (`BoardLookTests`).
import OnlySkyCore
import SwiftUI

/// The outline of a box. Each touches the middle of the four sides of its frame: arrows end there.
enum BoardShape {
    /// How far the points of a choice stick out.
    static let point: CGFloat = 13
    /// The band of a thing.
    static let band: CGFloat = 5
    static let fold: CGFloat = 11
    static let stepRadius: CGFloat = 11
    static let squareRadius: CGFloat = 4

    static func path(_ kind: BoardDiagram.Kind, in frame: CGRect) -> Path {
        switch kind {
        case .step: Path(roundedRect: frame, cornerRadius: stepRadius, style: .continuous)
        case .start: Path(roundedRect: frame, cornerRadius: min(frame.height / 2, 22), style: .circular)
        case .data: Path(roundedRect: frame, cornerRadius: squareRadius, style: .continuous)
        case .choice:
            outline([
                CGPoint(x: frame.minX, y: frame.midY), CGPoint(x: frame.minX + point, y: frame.minY), CGPoint(x: frame.maxX - point, y: frame.minY),
                CGPoint(x: frame.maxX, y: frame.midY), CGPoint(x: frame.maxX - point, y: frame.maxY), CGPoint(x: frame.minX + point, y: frame.maxY),
            ], radii: [0, 5, 5, 0, 5, 5])
        case .note:
            outline([
                CGPoint(x: frame.minX, y: frame.minY), CGPoint(x: frame.maxX - fold, y: frame.minY), CGPoint(x: frame.maxX, y: frame.minY + fold),
                CGPoint(x: frame.maxX, y: frame.maxY), CGPoint(x: frame.minX, y: frame.maxY),
            ], radii: [3, 1, 1, 3, 3])
        }
    }

    /// What a kind has besides its outline: a thing's band, a remark's folded corner.
    static func detail(_ kind: BoardDiagram.Kind, in frame: CGRect) -> Path? {
        switch kind {
        case .data:
            return path(kind, in: frame).intersection(Path(CGRect(x: frame.minX, y: frame.minY, width: band, height: frame.height)))
        case .note:
            return outline([
                CGPoint(x: frame.maxX - fold, y: frame.minY), CGPoint(x: frame.maxX, y: frame.minY + fold), CGPoint(x: frame.maxX - fold, y: frame.minY + fold),
            ], radii: [1, 1, 2.5])
        case .step, .start, .choice: return nil
        }
    }

    private static func outline(_ points: [CGPoint], radii: [CGFloat]) -> Path {
        Path { path in
            let last = points[points.count - 1]
            path.move(to: CGPoint(x: (last.x + points[0].x) / 2, y: (last.y + points[0].y) / 2))
            for (index, point) in points.enumerated() {
                path.addArc(tangent1End: point, tangent2End: points[(index + 1) % points.count], radius: max(0.01, radii[index]))
            }
            path.closeSubpath()
        }
    }
}

/// The colours of each kind.
enum BoardInk {
    struct Kind {
        let fill, rim: SkyColor.Shades
    }

    /// nil: a beginning is painted in the sky's own blue, with white words, in every look.
    static func kind(_ kind: BoardDiagram.Kind) -> Kind? {
        switch kind {
        case .start: nil
        case .step: Kind(
            fill: SkyColor.cardShades,
            rim: .init(light: 0xC6D0DD, dark: 0x465268, lightContrast: 0x485366, darkContrast: 0xAEB8C8)
        )
        case .choice: Kind(
            fill: .init(light: 0xFFF3DC, dark: 0x352A18, lightContrast: 0xFFFFFF, darkContrast: 0x1C150A),
            rim: .init(light: 0xE2A64E, dark: 0xB07C33, lightContrast: 0x874000, darkContrast: 0xFFC97F)
        )
        case .data: Kind(
            fill: .init(light: 0xE4F5F3, dark: 0x15302F, lightContrast: 0xFFFFFF, darkContrast: 0x08191A),
            rim: .init(light: 0x55AEA6, dark: 0x3A8C86, lightContrast: 0x06474A, darkContrast: 0xA9F0E8)
        )
        case .note: Kind(
            fill: .init(light: 0xF1EFFB, dark: 0x282742, lightContrast: 0xFFFFFF, darkContrast: 0x15142A),
            rim: .init(light: 0xB5AEDF, dark: 0x625C9C, lightContrast: 0x3F3580, darkContrast: 0xD4CCFF)
        )
        }
    }

    static let arrow = SkyColor.Shades(light: 0x7A8798, dark: 0x8491A6, lightContrast: 0x2A3342, darkContrast: 0xD5DCE8)
    static let skyTop: UInt32 = 0x1C6BDB
    static let skyBottom: UInt32 = 0x1254B8
}

struct BoardPainter {
    /// An arrow's line, its head, and the breath between the head and the box.
    static let line: CGFloat = 1.5
    static let head = CGSize(width: 8, height: 7.5)
    static let breath: CGFloat = 2

    let isDark: Bool
    let highContrast: Bool

    @MainActor
    func draw(_ scene: BoardScene, in context: GraphicsContext) {
        var context = context
        context.translateBy(x: scene.camera.origin.x, y: scene.camera.origin.y)
        context.scaleBy(x: scene.camera.scale, y: scene.camera.scale)
        arrows(scene.arrows, in: context)
        cards(scene.boxes, in: context)
        for box in scene.boxes { draw(box, in: context) }
    }

    private func color(_ shades: SkyColor.Shades) -> Color {
        Color(nsColor: SkyColor.rgb(shades.hex(isDark: isDark, highContrast: highContrast)))
    }

    // MARK: Boxes

    /// The shadows of all the boxes in one go, under them.
    private func cards(_ boxes: [BoardScene.Box], in context: GraphicsContext) {
        guard !highContrast else { return }
        var context = context
        context.addFilter(.shadow(color: .black.opacity(isDark ? 0.45 : 0.13), radius: isDark ? 3 : 2.5, y: 1.5))
        context.drawLayer { layer in
            for box in boxes {
                var one = placed(box, in: layer)
                one.opacity = box.presence
                one.fill(BoardShape.path(box.node.kind, in: box.frame), with: .color(isDark ? .black : .white))
            }
        }
    }

    /// A little smaller while it comes in.
    private func placed(_ box: BoardScene.Box, in context: GraphicsContext) -> GraphicsContext {
        guard box.presence < 1 else { return context }
        var context = context
        let growth = 0.9 + 0.1 * box.presence
        context.translateBy(x: box.frame.midX, y: box.frame.midY)
        context.scaleBy(x: growth, y: growth)
        context.translateBy(x: -box.frame.midX, y: -box.frame.midY)
        return context
    }

    @MainActor
    private func draw(_ box: BoardScene.Box, in context: GraphicsContext) {
        var context = placed(box, in: context)
        context.opacity = box.presence
        let (kind, frame) = (box.node.kind, box.frame)
        let shape = BoardShape.path(kind, in: frame)
        let words: Color
        if let ink = BoardInk.kind(kind) {
            context.fill(shape, with: .color(color(ink.fill)))
            // The rim inside the frame: arrows touch it.
            var inside = context
            inside.clip(to: shape)
            if let detail = BoardShape.detail(kind, in: frame) {
                inside.fill(detail, with: .color(color(ink.rim).opacity(kind == .note && !highContrast ? 0.55 : 1)))
            }
            inside.stroke(shape, with: .color(color(ink.rim)), lineWidth: highContrast ? 3 : 2)
            words = color(SkyColor.textShades)
        } else {
            context.fill(shape, with: .linearGradient(
                Gradient(colors: [Color(nsColor: SkyColor.rgb(BoardInk.skyTop)), Color(nsColor: SkyColor.rgb(BoardInk.skyBottom))]),
                startPoint: CGPoint(x: frame.midX, y: frame.minY), endPoint: CGPoint(x: frame.midX, y: frame.maxY)
            ))
            if highContrast, isDark {
                var inside = context
                inside.clip(to: shape)
                inside.stroke(shape, with: .color(.white), lineWidth: 3)
            }
            words = .white
        }
        // Words beside the band, not over the middle of it.
        let middle = CGPoint(x: frame.midX + (kind == .data ? BoardShape.band / 2 : 0), y: frame.midY)
        draw(box.text, font: BoardMeasure.font(kind), line: BoardMeasure.boxLine, color: words, at: middle, in: context)
    }

    private func draw(_ text: BoardText, font: NSFont, line: CGFloat, color: Color, at middle: CGPoint, in context: GraphicsContext) {
        let top = middle.y - line * CGFloat(text.lines.count) / 2
        for (index, words) in text.lines.enumerated() {
            context.draw(
                Text(verbatim: words).font(Font(font)).foregroundStyle(color), at: CGPoint(x: middle.x, y: top + line * (CGFloat(index) + 0.5)), anchor: .center
            )
        }
    }

    // MARK: Arrows

    /// In a layer of their own: what a label stands on is cut out of the lines, so the slab itself shows round the words.
    @MainActor
    private func arrows(_ arrows: [BoardScene.Arrow], in context: GraphicsContext) {
        guard !arrows.isEmpty else { return }
        let ink = GraphicsContext.Shading.color(color(BoardInk.arrow))
        context.drawLayer { layer in
            for arrow in arrows {
                var one = layer
                one.opacity = arrow.presence
                let (line, head) = Self.paths(arrow.line)
                one.stroke(line, with: ink, style: StrokeStyle(lineWidth: highContrast ? 2 : Self.line, lineCap: .round, lineJoin: .round))
                one.fill(head, with: ink)
                one.stroke(head, with: ink, style: StrokeStyle(lineWidth: 1, lineJoin: .round))
            }
            for arrow in arrows {
                guard let text = arrow.text else { continue }
                let size = BoardMeasure.size(ofLink: text)
                let patch = CGRect(x: arrow.label.x - size.width / 2, y: arrow.label.y - size.height / 2, width: size.width, height: size.height)
                var cut = layer
                cut.blendMode = .destinationOut
                cut.opacity = arrow.presence
                cut.fill(Path(roundedRect: patch, cornerRadius: 5), with: .color(.black))
                var over = layer
                over.opacity = arrow.presence
                draw(text, font: BoardMeasure.linkFont, line: BoardMeasure.linkLine, color: color(SkyColor.secondaryShades), at: arrow.label, in: over)
            }
        }
    }

    /// The line, ending inside the head, and the head, its tip just off the box.
    static func paths(_ line: BoardScene.Line) -> (line: Path, head: Path) {
        let start: CGPoint
        var steps: [BoardCurve.Step]
        switch line {
        case .route(let points, let down): (start, steps) = (points[0], BoardCurve.steps(points, down: down))
        case .free(let points): (start, steps) = (points[0], points.dropFirst().map(BoardCurve.Step.line))
        }
        guard let last = steps.last else { return (Path(), Path()) }
        let before = steps.count > 1 ? steps[steps.count - 2].end : start
        let from: CGPoint = if case .curve(let end, _, let control) = last, control != end { control } else { before }
        let (dx, dy) = (last.end.x - from.x, last.end.y - from.y)
        let length = max(0.001, hypot(dx, dy))
        let way = CGVector(dx: dx / length, dy: dy / length)
        func back(_ point: CGPoint, _ distance: CGFloat, aside: CGFloat = 0) -> CGPoint {
            CGPoint(x: point.x - way.dx * distance - way.dy * aside, y: point.y - way.dy * distance + way.dx * aside)
        }
        // Not past the beginning of a very short last piece.
        let stop = min(breath + head.width * 0.8, length * 0.9)
        switch last {
        case .line(let end): steps[steps.count - 1] = .line(back(end, stop))
        case .curve(let end, let one, let two): steps[steps.count - 1] = .curve(back(end, stop), control1: one, control2: back(two, stop))
        }
        let path = Path { path in
            path.move(to: start)
            for step in steps {
                switch step {
                case .line(let end): path.addLine(to: end)
                case .curve(let end, let one, let two): path.addCurve(to: end, control1: one, control2: two)
                }
            }
        }
        let tip = last.end
        let arrowhead = Path { path in
            path.move(to: back(tip, breath))
            path.addLine(to: back(tip, breath + head.width, aside: head.height / 2))
            path.addLine(to: back(tip, breath + head.width * 0.78))
            path.addLine(to: back(tip, breath + head.width, aside: -head.height / 2))
            path.closeSubpath()
        }
        return (path, arrowhead)
    }
}
