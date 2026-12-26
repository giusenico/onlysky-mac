// OnlySkyContract — the connected displays at one moment: which one to look at, and what each is called.
import CoreGraphics
import Foundation

public struct DisplayLayout: Equatable, Sendable {
    /// Global points, origin at the main display's top-left corner; the main one first. Empty: not known.
    public let bounds: [CGRect]

    public init(_ bounds: [CGRect] = []) {
        self.bounds = bounds
    }

    public var hasOthers: Bool { bounds.count > 1 }

    /// The display to look at: the one holding the largest part of the window in front (the main one between equals); with no
    /// window on any, the pointer's; else the main one.
    public func index(window: CGRect?, pointer: CGPoint?) -> Int? {
        window.flatMap(index(holding:)) ?? pointer.flatMap { point in bounds.firstIndex { $0.contains(point) } } ?? (bounds.isEmpty ? nil : 0)
    }

    /// The display holding the largest part of `rect`, the first between equals; nil when it is on none.
    public func index(holding rect: CGRect) -> Int? {
        let shared = bounds.map { display -> CGFloat in
            let common = display.intersection(rect)
            return common.isNull ? 0 : common.width * common.height
        }
        guard let largest = shared.max(), largest > 0 else { return nil }
        return shared.firstIndex(of: largest)
    }

    /// "main", and the side of it each other is on: "left", "right", "above", "below". A second one on the same side, farther
    /// away or more to a corner, is "left 2". In the order of `bounds`.
    public var names: [String] {
        guard let main = bounds.first else { return [] }
        let places = bounds.map { Self.place(of: $0, from: main) }
        var names = places.map(\.side)
        names[0] = "main"
        var taken: [String: Int] = [:]
        let nearestFirst = bounds.indices.dropFirst().sorted { (places[$0].gap, places[$0].aside) < (places[$1].gap, places[$1].aside) }
        for index in nearestFirst {
            let count = taken[names[index], default: 0] + 1
            taken[names[index]] = count
            if count > 1 { names[index] += " \(count)" }
        }
        return names
    }

    public func index(named name: String) -> Int? {
        names.firstIndex(of: name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    /// The edge of the main one it lies beyond (at a corner, left or right), how far beyond, and how far from level with it.
    private static func place(of display: CGRect, from main: CGRect) -> (side: String, gap: CGFloat, aside: CGFloat) {
        let (across, down) = (abs(display.midX - main.midX), abs(display.midY - main.midY))
        let beyond: [(side: String, gap: CGFloat, aside: CGFloat)] = [
            ("left", main.minX - display.maxX, down), ("right", display.minX - main.maxX, down),
            ("above", main.minY - display.maxY, across), ("below", display.minY - main.maxY, across),
        ]
        return beyond.max { $0.gap < $1.gap } ?? beyond[1]
    }
}

extension CapturedFrame {
    /// Which of `displays` it shows, whole or in part; nil when they are not known.
    public var display: Int? { displays.bounds.firstIndex { $0.contains(origin) } }

    /// It shows the display `window` (global points) is on. True when there is only one, or nothing to tell by.
    public func showsDisplay(of window: CGRect) -> Bool {
        guard displays.hasOthers, let index = displays.index(holding: window) else { return true }
        return index == display
    }
}
