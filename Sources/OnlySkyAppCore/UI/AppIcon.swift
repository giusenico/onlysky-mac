// OnlySkyAppCore — OnlySky's icon, drawn here (no image file): the cloud on a day's sky, on macOS's rounded tile. The app
// sets it at launch, for the alerts and panels that show the running app's icon; the bundle's own icon file (Finder, System
// Settings) is made elsewhere.
import AppKit
import SwiftUI

public enum AppIcon {
    /// On the 1024-pixel grid: the tile is 824 wide, its corners 185.
    @MainActor
    public static func image(side: CGFloat = 256) -> NSImage {
        NSImage(size: NSSize(width: side, height: side), flipped: true) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let unit = bounds.width / 1024
            let tile = CGRect(x: 100 * unit, y: 100 * unit, width: 824 * unit, height: 824 * unit)
            let shape = RoundedRectangle(cornerRadius: 185 * unit, style: .continuous).path(in: tile).cgPath
            context.saveGState()
            context.addPath(shape)
            context.clip()
            let sky = SkyHour.day.stops.map { SkyColor.rgb($0).cgColor } as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: sky, locations: [0, 0.52, 1]) {
                context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: tile.minY), end: CGPoint(x: 0, y: tile.maxY), options: [])
            }
            let width = 540 * unit
            let cloud = CGRect(x: tile.midX - width / 2, y: tile.midY - width / SkyCloud.aspect / 2 + 14 * unit, width: width, height: width / SkyCloud.aspect)
            // A far cloud, then OnlySky's.
            context.setFillColor(NSColor.white.withAlphaComponent(0.28).cgColor)
            context.addPath(SkyCloud.cgPath(in: cloud.offsetBy(dx: 235 * unit, dy: -170 * unit).insetBy(dx: 90 * unit, dy: 60 * unit)))
            context.fillPath()
            context.setShadow(offset: CGSize(width: 0, height: -14 * unit), blur: 40 * unit, color: SkyColor.rgb(0x0D47A8).withAlphaComponent(0.45).cgColor)
            context.setFillColor(NSColor.white.cgColor)
            context.addPath(SkyCloud.cgPath(in: cloud))
            context.fillPath()
            context.restoreGState()
            return true
        }
    }
}
