// OnlySkyAppCore — the board as a picture to paste or save: the whole diagram, not just what the window shows, at
// 2x, with its title, on the slab's own colour, solid. It is OnlySky's own drawing into a bitmap: nothing is read from the screen.
import AppKit
import OnlySkyCore
import SwiftUI

@MainActor
enum BoardPicture {
    static let margin: CGFloat = 32
    static let titleGap: CGFloat = 22
    static let scale: CGFloat = 2
    static let titleFont = NSFont.systemFont(ofSize: 20, weight: .semibold)

    private static func titleSize(_ title: String) -> CGSize {
        guard !title.isEmpty else { return .zero }
        return CGSize(width: ceil(BoardMeasure.length(title, titleFont)) + 2, height: 26)
    }

    /// In points: whole ones, so that nothing is cut at the edge.
    static func size(of display: BoardDisplay) -> CGSize {
        let (drawing, title) = (display.placement.size, titleSize(display.diagram.title))
        return CGSize(
            width: ceil(max(drawing.width, title.width)) + 2 * margin,
            height: ceil(drawing.height) + 2 * margin + (title.height > 0 ? title.height + titleGap : 0)
        )
    }

    /// nil when no bitmap could be made. In the look OnlySky has now, unless one is given.
    static func png(of display: BoardDisplay, isDark: Bool? = nil, highContrast: Bool? = nil) -> Data? {
        let match = NSApplication.shared.effectiveAppearance.bestMatch(
            from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]
        )
        let isDark = isDark ?? (match == .darkAqua || match == .accessibilityHighContrastDarkAqua)
        let highContrast = highContrast ?? (match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua)
        let size = size(of: display)
        let sheet = BoardSheetView(display: display, size: size, isDark: isDark, highContrast: highContrast)
        // Into a bitmap of our own: a long flow is larger than the largest image the renderer makes by itself.
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let bitmap = CGContext(
            data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        bitmap.scaleBy(x: scale, y: scale)
        ImageRenderer(content: sheet).render(rasterizationScale: scale) { _, draw in draw(bitmap) }
        guard let image = bitmap.makeImage() else { return nil }
        let picture = NSBitmapImageRep(cgImage: image)
        // Pasted at its own size, sharp on a Retina display.
        picture.size = size
        return picture.representation(using: .png, properties: [:])
    }
}

private struct BoardSheetView: View {
    let display: BoardDisplay
    let size: CGSize
    let isDark: Bool
    let highContrast: Bool

    private func color(_ shades: SkyColor.Shades) -> Color { Color(nsColor: SkyColor.rgb(shades.hex(isDark: isDark, highContrast: highContrast))) }

    var body: some View {
        let title = display.diagram.title
        VStack(alignment: .leading, spacing: BoardPicture.titleGap) {
            if !title.isEmpty {
                Text(verbatim: title).font(Font(BoardPicture.titleFont)).foregroundStyle(color(SkyColor.textShades)).lineLimit(1).fixedSize().frame(height: 26)
            }
            Canvas { context, room in
                let camera = BoardCamera(origin: CGPoint(x: ((room.width - display.placement.size.width) / 2).rounded(.down), y: 0))
                BoardPainter(isDark: isDark, highContrast: highContrast).draw(BoardScene(display, camera: camera), in: context)
            }
        }
        .padding(BoardPicture.margin)
        .frame(width: size.width, height: size.height)
        .background(color(SkyColor.slabShades))
        .environment(\.colorScheme, isDark ? .dark : .light)
    }
}
