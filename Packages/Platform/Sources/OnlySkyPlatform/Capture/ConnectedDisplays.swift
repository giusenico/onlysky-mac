import CoreGraphics
import Foundation
import OnlySkyContract

/// A display that can be captured.
struct ConnectedDisplay: Equatable, Sendable {
    let id: CGDirectDisplayID
    /// Global points, origin at the main display's top-left corner.
    let bounds: CGRect
    /// Its own pixels per point: a 1× display may stand beside a 2× one.
    let scale: Double
}

/// The displays connected now, the main one first.
public enum ConnectedDisplays {
    public static func layout() -> DisplayLayout {
        DisplayLayout(current().map(\.bounds))
    }

    static func current() -> [ConnectedDisplay] {
        // The main one is there even when none is listed (all asleep).
        let ids = active()
        return arranged((ids.isEmpty ? [CGMainDisplayID()] : ids).map { id in
            // Both of the mode, so that a display turned on its side has the right one too.
            let mode = CGDisplayCopyDisplayMode(id)
            let scale = mode.map { $0.width > 0 ? Double($0.pixelWidth) / Double($0.width) : 1 } ?? 1
            return ConnectedDisplay(id: id, bounds: CGDisplayBounds(id), scale: scale)
        })
    }

    static func active() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return [] }
        return Array(displays.prefix(Int(count)))
    }

    /// The main one (at the global origin) first; without those of no size, and those showing the same as one before (mirrored).
    static func arranged(_ displays: [ConnectedDisplay]) -> [ConnectedDisplay] {
        var kept: [ConnectedDisplay] = []
        for display in displays.filter({ $0.bounds.origin == .zero }) + displays.filter({ $0.bounds.origin != .zero })
        where display.bounds.width > 0 && display.bounds.height > 0 && !kept.contains(where: { $0.bounds == display.bounds }) {
            kept.append(display)
        }
        return kept
    }
}

/// What one screenshot takes: a display, whole or in part, and the size of its picture.
struct CaptureTarget: Equatable, Sendable {
    let display: ConnectedDisplay
    /// The part, in points from the display's own top-left corner; nil: all of it.
    let source: CGRect?
    let pixelWidth: Int
    let pixelHeight: Int
    let displays: DisplayLayout

    private init(_ display: ConnectedDisplay, source: CGRect?, of displays: [ConnectedDisplay], maxLongEdge: Int) {
        self.display = display
        self.source = source
        self.displays = DisplayLayout(displays.map(\.bounds))
        (pixelWidth, pixelHeight) = CaptureGeometry.outputSize(
            pointSize: source?.size ?? display.bounds.size, backingScale: display.scale, maxLongEdge: maxLongEdge)
    }

    static func whole(_ index: Int, of displays: [ConnectedDisplay], maxLongEdge: Int) -> CaptureTarget {
        CaptureTarget(displays[index], source: nil, of: displays, maxLongEdge: maxLongEdge)
    }

    /// `region`, in global points, on the display that holds most of it, clipped to that one; nil when it is on none.
    static func region(_ region: CGRect, of displays: [ConnectedDisplay], maxLongEdge: Int) -> CaptureTarget? {
        guard let index = DisplayLayout(displays.map(\.bounds)).index(holding: region),
              let source = CaptureGeometry.regionSource(region, display: displays[index].bounds) else { return nil }
        return CaptureTarget(displays[index], source: source, of: displays, maxLongEdge: maxLongEdge)
    }

    /// The picture taken, with where it lies. Its size is the image's own, which may not be exactly the one asked for.
    func frame(jpeg: Data, pixelWidth: Int, pixelHeight: Int, takenAt: Date) -> CapturedFrame {
        let corner = source?.origin ?? .zero
        return CapturedFrame(
            jpeg: jpeg,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            pointsPerPixel: CaptureGeometry.pointsPerPixel(pointWidth: Double(source?.width ?? display.bounds.width), pixelWidth: pixelWidth),
            takenAt: takenAt,
            origin: CGPoint(x: display.bounds.minX + corner.x, y: display.bounds.minY + corner.y),
            displays: displays
        )
    }
}
