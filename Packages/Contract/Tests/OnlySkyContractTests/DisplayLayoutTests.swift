import CoreGraphics
import Foundation
import OnlySkyContract
import Testing

/// A laptop's display with others around it.
private let main = CGRect(x: 0, y: 0, width: 1512, height: 982)
private let left = CGRect(x: -1920, y: -98, width: 1920, height: 1080)
private let right = CGRect(x: 1512, y: 0, width: 2560, height: 1440)
private let above = CGRect(x: -204, y: -1080, width: 1920, height: 1080)
private let below = CGRect(x: 100, y: 982, width: 1024, height: 768)

@Suite("The connected displays")
struct DisplayLayoutTests {
    @Test("Each is called by the side of the main one it is on")
    func names() {
        #expect(DisplayLayout([main]).names == ["main"])
        #expect(DisplayLayout([main, left, right, above, below]).names == ["main", "left", "right", "above", "below"])
    }

    @Test("Two on the same side: the nearer one has the plain name, whatever their order")
    func sameSide() {
        let farther = CGRect(x: 4072, y: 0, width: 1920, height: 1080)
        #expect(DisplayLayout([main, farther, right]).names == ["main", "right 2", "right"])
        // Over the one on the right: on the right of the main one too, and farther.
        let corner = CGRect(x: 1512, y: -1080, width: 1920, height: 1080)
        #expect(DisplayLayout([main, corner, right]).names == ["main", "right 2", "right"])
    }

    @Test("Found again by name, as a model may write it")
    func named() {
        let layout = DisplayLayout([main, left, right])
        #expect(layout.index(named: "right") == 2)
        #expect(layout.index(named: " Left ") == 1)
        #expect(layout.index(named: "main") == 0)
        #expect(layout.index(named: "above") == nil)
        #expect(layout.index(named: "") == nil)
    }

    @Test("The one to look at: the largest part of the window, then the pointer, then the main one")
    func chosen() {
        let layout = DisplayLayout([main, left, right])
        let pointer = CGPoint(x: 2000, y: 700)
        #expect(layout.index(window: CGRect(x: -1000, y: 0, width: 800, height: 600), pointer: pointer) == 1)
        // Across two: 700 points of it on the right, 300 on the main one, and the other way round.
        #expect(layout.index(window: CGRect(x: 1212, y: 100, width: 1000, height: 600), pointer: nil) == 2)
        #expect(layout.index(window: CGRect(x: 812, y: 100, width: 1000, height: 600), pointer: pointer) == 0)
        // Half and half: the main one, always.
        #expect(DisplayLayout([main, right]).index(window: CGRect(x: 1412, y: 100, width: 200, height: 600), pointer: pointer) == 0)
        // No window, or one on no display.
        #expect(layout.index(window: nil, pointer: pointer) == 2)
        #expect(layout.index(window: CGRect(x: 9000, y: 9000, width: 500, height: 500), pointer: pointer) == 2)
        #expect(layout.index(window: .zero, pointer: CGPoint(x: -5000, y: 0)) == 0)
        #expect(layout.index(window: nil, pointer: nil) == 0)
        #expect(DisplayLayout().index(window: main, pointer: pointer) == nil)
    }

    @Test("A frame knows which display it shows, and whether a window is on that one")
    func shown() {
        func frame(_ origin: CGPoint, _ layout: DisplayLayout) -> CapturedFrame {
            CapturedFrame(jpeg: Data([1]), pixelWidth: 1280, pixelHeight: 720, pointsPerPixel: 1.5, takenAt: Date(), origin: origin, displays: layout)
        }
        let layout = DisplayLayout([main, left])
        #expect(frame(left.origin, layout).display == 1)
        #expect(frame(.zero, layout).display == 0)
        let window = CGRect(x: -900, y: 0, width: 800, height: 600)
        #expect(frame(left.origin, layout).showsDisplay(of: window))
        #expect(!frame(.zero, layout).showsDisplay(of: window))
        // Nothing to compare with: as before there were several.
        #expect(frame(.zero, DisplayLayout()).showsDisplay(of: window))
        #expect(frame(.zero, DisplayLayout([main])).showsDisplay(of: window))
        #expect(frame(.zero, layout).showsDisplay(of: CGRect(x: 9000, y: 0, width: 100, height: 100)))
    }

    @Test("A frame made as before lies at the origin and knows no display")
    func defaults() {
        let frame = CapturedFrame(jpeg: Data([1]), pixelWidth: 1280, pixelHeight: 720, pointsPerPixel: 1.5, takenAt: Date())
        #expect(frame.origin == .zero)
        #expect(frame.displays == DisplayLayout())
        #expect(!frame.displays.hasOthers && frame.display == nil)
    }
}
