// Which display a capture takes, and where its picture lies: pure, with displays that need not be there.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

/// A Retina laptop (2×) with ordinary (1×) displays left of it and above it, and a 5K one (2×) on its right.
private let laptop = ConnectedDisplay(id: 1, bounds: CGRect(x: 0, y: 0, width: 1512, height: 982), scale: 2)
private let left = ConnectedDisplay(id: 2, bounds: CGRect(x: -1920, y: -98, width: 1920, height: 1080), scale: 1)
private let right = ConnectedDisplay(id: 3, bounds: CGRect(x: 1512, y: 0, width: 2560, height: 1440), scale: 2)
private let above = ConnectedDisplay(id: 4, bounds: CGRect(x: 100, y: -768, width: 1024, height: 768), scale: 1)
private let below = ConnectedDisplay(id: 5, bounds: CGRect(x: 100, y: 982, width: 1080, height: 1920), scale: 1)
private let all = [laptop, left, right, above, below]

private func picture(_ target: CaptureTarget) -> CapturedFrame {
    target.frame(jpeg: Data([1]), pixelWidth: target.pixelWidth, pixelHeight: target.pixelHeight, takenAt: Date())
}

/// The global point a pixel of `frame` shows.
private func point(_ x: Double, _ y: Double, in frame: CapturedFrame) -> CGPoint {
    CGPoint(x: frame.origin.x + x * frame.pointsPerPixel, y: frame.origin.y + y * frame.pointsPerPixel)
}

@Suite("Capturing any display")
struct DisplayCaptureTests {
    @Test("A whole display: its own size and scale, and its picture lies where the display does", arguments: [
        (0, 1280, 831), (1, 1280, 720), (2, 1280, 720), (3, 1024, 768), (4, 720, 1280),
    ])
    func whole(index: Int, width: Int, height: Int) {
        let target = CaptureTarget.whole(index, of: all, maxLongEdge: 1280)
        #expect(target.display == all[index] && target.source == nil)
        #expect(target.pixelWidth == width && target.pixelHeight == height)

        let frame = picture(target)
        #expect(frame.origin == all[index].bounds.origin)
        #expect(frame.display == index)
        #expect(frame.displays.bounds == all.map(\.bounds))
        // The middle of the picture is the middle of the display, to less than a point.
        let middle = point(Double(width) / 2, Double(height) / 2, in: frame)
        #expect(abs(middle.x - all[index].bounds.midX) < 1 && abs(middle.y - all[index].bounds.midY) < 1)
    }

    @Test("A point of any display is found again from its pixel", arguments: all)
    func roundTrip(display: ConnectedDisplay) throws {
        let frame = picture(.whole(try #require(all.firstIndex(of: display)), of: all, maxLongEdge: 1280))
        for share in [0.0, 0.25, 0.5, 0.99] {
            let there = CGPoint(x: display.bounds.minX + display.bounds.width * share, y: display.bounds.minY + display.bounds.height * share)
            let pixel = CGPoint(x: (there.x - frame.origin.x) / frame.pointsPerPixel, y: (there.y - frame.origin.y) / frame.pointsPerPixel)
            #expect(pixel.x >= 0 && pixel.x < Double(frame.pixelWidth) && pixel.y >= 0 && pixel.y <= Double(frame.pixelHeight))
            let back = point(pixel.x, pixel.y, in: frame)
            #expect(abs(back.x - there.x) < 0.001 && abs(back.y - there.y) < 0.001)
        }
    }

    @Test("A zoom is taken on the display its region is on, at that display's own resolution")
    func zoom() throws {
        let onLeft = try #require(CaptureTarget.region(CGRect(x: -1820, y: 2, width: 400, height: 200), of: all, maxLongEdge: 1280))
        #expect(onLeft.display == left)
        #expect(onLeft.source == CGRect(x: 100, y: 100, width: 400, height: 200))
        #expect(onLeft.pixelWidth == 400 && onLeft.pixelHeight == 200)
        #expect(picture(onLeft).origin == CGPoint(x: -1820, y: 2))

        let onRight = try #require(CaptureTarget.region(CGRect(x: 1612, y: 50, width: 400, height: 200), of: all, maxLongEdge: 1280))
        #expect(onRight.display == right)
        #expect(onRight.source == CGRect(x: 100, y: 50, width: 400, height: 200))
        #expect(onRight.pixelWidth == 800 && onRight.pixelHeight == 400)
        #expect(picture(onRight).pointsPerPixel == 0.5)

        // Across two displays: the part on the one that holds most of it.
        let across = try #require(CaptureTarget.region(CGRect(x: -100, y: 100, width: 400, height: 200), of: all, maxLongEdge: 1280))
        #expect(across.display == laptop && across.source == CGRect(x: 0, y: 100, width: 300, height: 200))
        #expect(picture(across).origin == CGPoint(x: 0, y: 100))
    }

    @Test("A region on no display: nothing, never another place")
    func zoomNowhere() {
        #expect(CaptureTarget.region(CGRect(x: -1820, y: 2, width: 400, height: 200), of: [laptop, right], maxLongEdge: 1280) == nil)
        #expect(CaptureTarget.region(.null, of: all, maxLongEdge: 1280) == nil)
    }

    @Test("One display: the frame is what it always was")
    func alone() throws {
        let frame = picture(.whole(0, of: [laptop], maxLongEdge: 1280))
        #expect(frame.origin == .zero && !frame.displays.hasOthers)
        #expect(frame.pixelWidth == 1280 && frame.pixelHeight == 831 && frame.pointsPerPixel == 1512.0 / 1280)
        let region = try #require(CaptureTarget.region(CGRect(x: 1400, y: 900, width: 300, height: 300), of: [laptop], maxLongEdge: 1280))
        #expect(region.source == CGRect(x: 1400, y: 900, width: 112, height: 82))
        #expect(region.pixelWidth == 224 && region.pixelHeight == 164)
    }

    @Test("The main display first, a mirrored one once, nothing with no size")
    func arranged() {
        let mirror = ConnectedDisplay(id: 9, bounds: laptop.bounds, scale: 1)
        let empty = ConnectedDisplay(id: 8, bounds: .zero, scale: 1)
        #expect(ConnectedDisplays.arranged([left, laptop, mirror, empty, right]) == [laptop, left, right])
        #expect(ConnectedDisplays.arranged([]) == [])
    }
}

@Suite("Which display the capturer takes")
struct DisplayChoiceTests {
    private struct Front: FrontWindowLocating {
        let window: FrontWindow?
        let asked: @Sendable () -> Void
        func frontWindow() async -> FrontWindow? {
            asked()
            return window
        }
    }

    private func choice(_ frame: CGRect?, pointer: CGPoint? = nil, of displays: [ConnectedDisplay] = all) async -> (index: Int?, asked: Int) {
        let calls = CallCounter()
        let front = Front(window: frame.map { FrontWindow(bundleID: "a", appName: "A", frame: $0) }) { calls.add() }
        let capturer = ScreenCapturer(frontWindow: front, pointer: { pointer })
        return (await capturer.displayInUse(of: displays), calls.count)
    }

    @Test("The front window's; it follows the window; with none the pointer's, else the main one")
    func inUse() async {
        #expect(await choice(CGRect(x: -1500, y: 0, width: 900, height: 700)).index == 1)
        #expect(await choice(CGRect(x: 1700, y: 0, width: 900, height: 700)).index == 2)
        #expect(await choice(nil, pointer: CGPoint(x: 300, y: -200)).index == 3)
        #expect(await choice(nil).index == 0)
    }

    @Test("With one display nobody is asked where the window is")
    func alone() async {
        let (index, asked) = await choice(CGRect(x: -1500, y: 0, width: 900, height: 700), of: [laptop])
        #expect(index == 0 && asked == 0)
    }

    @Test("Its display unplugged: the window is where the system put it, and that is what is looked at")
    func unplugged() async {
        #expect(await choice(CGRect(x: 100, y: 50, width: 900, height: 700), of: [laptop, right]).index == 0)
        #expect(await choice(CGRect(x: 100, y: 50, width: 900, height: 700), of: []).index == nil)
    }
}

private final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    var count: Int { lock.withLock { calls } }
    func add() { lock.withLock { calls += 1 } }
}

@Suite("Frames of two displays are never the same picture")
struct DisplayFrameComparisonTests {
    @Test("Equal pixels on another display count as a change")
    func otherDisplay() {
        let pixels = [UInt8](repeating: 128, count: 4)
        let here = LumaFrame(width: 2, height: 2, pixels: pixels)
        let there = LumaFrame(width: 2, height: 2, pixels: pixels, origin: CGPoint(x: -1920, y: 0))
        #expect(here.changedFraction(comparedTo: here) == 0)
        #expect(there.changedFraction(comparedTo: there) == 0)
        #expect(there.changedFraction(comparedTo: here) == 1)
    }
}
