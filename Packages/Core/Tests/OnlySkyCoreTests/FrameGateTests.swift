import Foundation
import Testing
@testable import OnlySkyCore

/// A uniform grey frame.
private func frame(_ width: Int, _ height: Int, value: UInt8 = 100) -> [UInt8] {
    [UInt8](repeating: value, count: width * height)
}

/// Sets every pixel of grid cells `cells` (indices in row-major order of a columns×rows grid) to `value`.
private func paint(_ pixels: inout [UInt8], width: Int, height: Int, columns: Int, rows: Int, cells: Range<Int>, value: UInt8) {
    for cell in cells {
        let column = cell % columns, row = cell / columns
        let x0 = column * width / columns, x1 = (column + 1) * width / columns
        let y0 = row * height / rows, y1 = (row + 1) * height / rows
        for y in y0..<y1 {
            for x in x0..<x1 { pixels[y * width + x] = value }
        }
    }
}

/// `#expect` cannot call a mutating method, so the tests drive the gate through a reference.
private final class Box {
    var gate: FrameGate
    init(_ gate: FrameGate) { self.gate = gate }
    func changed(luma: [UInt8], width: Int, height: Int) -> Bool { gate.changed(luma: luma, width: width, height: height) }
}

@Suite("FrameGate")
struct FrameGateTests {
    // 640×400 with the default 32×20 grid: 640 cells of 20×20 pixels; 2% of 640 = 12.8 cells.
    let width = 640, height = 400

    @Test("the first frame is a change")
    func firstFrame() {
        let gate = Box(FrameGate())
        #expect(gate.changed(luma: frame(width, height), width: width, height: height))
    }

    @Test("an identical frame is not a change")
    func identical() {
        let gate = Box(FrameGate())
        let pixels = frame(width, height)
        _ = gate.changed(luma: pixels, width: width, height: height)
        #expect(!gate.changed(luma: pixels, width: width, height: height))
        #expect(!gate.changed(luma: pixels, width: width, height: height))
    }

    @Test("13 changed cells (more than 2%) is a change; 12 is not")
    func threshold() {
        let gate = Box(FrameGate())
        let base = frame(width, height)
        _ = gate.changed(luma: base, width: width, height: height)

        var twelve = base
        paint(&twelve, width: width, height: height, columns: 32, rows: 20, cells: 0..<12, value: 200)
        #expect(!gate.changed(luma: twelve, width: width, height: height))

        let gate2 = Box(FrameGate())
        _ = gate2.changed(luma: base, width: width, height: height)
        var thirteen = base
        paint(&thirteen, width: width, height: height, columns: 32, rows: 20, cells: 100..<113, value: 200)
        #expect(gate2.changed(luma: thirteen, width: width, height: height))
    }

    @Test("a cell changes only if its mean moves by more than 8/255")
    func cellDelta() {
        let gate = Box(FrameGate())
        _ = gate.changed(luma: frame(width, height, value: 100), width: width, height: height)
        #expect(!gate.changed(luma: frame(width, height, value: 108), width: width, height: height))
        #expect(gate.changed(luma: frame(width, height, value: 117), width: width, height: height))
    }

    @Test("each frame is compared with the one just before it")
    func consecutive() {
        let gate = Box(FrameGate())
        _ = gate.changed(luma: frame(width, height, value: 0), width: width, height: height)
        #expect(gate.changed(luma: frame(width, height, value: 255), width: width, height: height))
        #expect(!gate.changed(luma: frame(width, height, value: 255), width: width, height: height))
    }

    @Test("a frame of different dimensions is a change")
    func dimensions() {
        let gate = Box(FrameGate())
        _ = gate.changed(luma: frame(width, height), width: width, height: height)
        #expect(gate.changed(luma: frame(320, 200), width: 320, height: 200))
        #expect(!gate.changed(luma: frame(320, 200), width: 320, height: 200))
    }

    @Test("an invalid buffer counts as a change and leaves the reference frame alone")
    func invalid() {
        let gate = Box(FrameGate())
        let pixels = frame(width, height)
        _ = gate.changed(luma: pixels, width: width, height: height)
        #expect(gate.changed(luma: [1, 2, 3], width: width, height: height))
        #expect(gate.changed(luma: [], width: 0, height: 0))
        #expect(gate.changed(luma: pixels, width: -1, height: height))
        #expect(!gate.changed(luma: pixels, width: width, height: height))
    }

    @Test("images smaller than the grid work")
    func tinyImage() {
        let gate = Box(FrameGate())
        let pixels: [UInt8] = (0..<50).map { UInt8($0 * 5) }
        #expect(gate.changed(luma: pixels, width: 10, height: 5))
        #expect(!gate.changed(luma: pixels, width: 10, height: 5))
        // 10×5 pixels → a 10×5 grid of one-pixel cells: 2 of 50 cells is 4% (> 2%), 1 is exactly 2% (not more).
        var one = pixels
        one[0] = 255
        #expect(!gate.changed(luma: one, width: 10, height: 5))
        var two = one
        two[1] = 255
        two[2] = 255
        #expect(gate.changed(luma: two, width: 10, height: 5))
    }

    @Test("rows padded to a wider stride are read correctly; padding bytes are ignored")
    func stride() {
        let w = 64, h = 40, stride = 72
        var a = [UInt8](repeating: 50, count: stride * h)
        var b = a
        for y in 0..<h {
            for x in w..<stride {
                a[y * stride + x] = 0
                b[y * stride + x] = 255
            }
        }
        let gate = Box(FrameGate())
        _ = gate.changed(luma: a, width: w, height: h)
        #expect(!gate.changed(luma: b, width: w, height: h))
    }

    @Test("custom grid and threshold")
    func custom() {
        let gate = Box(FrameGate(columns: 2, rows: 2, threshold: 0.5))
        let base = frame(100, 100)
        _ = gate.changed(luma: base, width: 100, height: 100)
        var oneQuarter = base
        paint(&oneQuarter, width: 100, height: 100, columns: 2, rows: 2, cells: 0..<1, value: 255)
        #expect(!gate.changed(luma: oneQuarter, width: 100, height: 100))
        let gate2 = Box(FrameGate(columns: 2, rows: 2, threshold: 0.5))
        _ = gate2.changed(luma: base, width: 100, height: 100)
        var threeQuarters = base
        paint(&threeQuarters, width: 100, height: 100, columns: 2, rows: 2, cells: 0..<3, value: 255)
        #expect(gate2.changed(luma: threeQuarters, width: 100, height: 100))
    }

    @Test("a full-HD frame is processed quickly")
    func performance() {
        let gate = Box(FrameGate())
        let a = frame(1920, 1080, value: 10)
        let b = frame(1920, 1080, value: 10)
        _ = gate.changed(luma: a, width: 1920, height: 1080)
        let start = ContinuousClock.now
        #expect(!gate.changed(luma: b, width: 1920, height: 1080))
        #expect(ContinuousClock.now - start < .seconds(3))  // generous: suites run in parallel on a busy Mac
    }
}
