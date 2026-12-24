// OnlySkyCore — cheap "did the screen change?" test on a grey-scale frame, used to detect when the screen
// has settled after an action.

/// Splits each luma frame into a `columns`×`rows` grid and averages every cell. A cell has changed when
/// its mean moves by more than 8/255 from the previous frame; the frame has changed when the fraction of
/// changed cells is greater than `threshold`. The first frame, a frame of new dimensions and an invalid
/// buffer all count as changed (an invalid buffer does not replace the reference frame).
public struct FrameGate: Sendable {
    public let columns: Int
    public let rows: Int
    public let threshold: Double

    /// A cell changes when its mean (0...255) moves by more than this.
    static let cellDelta = 8.0

    private var previousMeans: [Double] = []
    private var previousWidth = 0
    private var previousHeight = 0

    public init(columns: Int = 32, rows: Int = 20, threshold: Double = 0.02) {
        self.columns = max(1, columns)
        self.rows = max(1, rows)
        self.threshold = threshold
    }

    /// `luma`: 8-bit grey, row-major, `width`×`height` pixels. Rows may be padded: if `luma.count` is a
    /// multiple of `height` and at least `width` per row, that multiple is taken as the row stride.
    public mutating func changed(luma: [UInt8], width: Int, height: Int) -> Bool {
        guard width > 0, height > 0,
              case let (pixels, overflow) = width.multipliedReportingOverflow(by: height), !overflow,
              luma.count >= pixels
        else { return true }
        let stride = luma.count % height == 0 ? luma.count / height : width

        let means = Self.cellMeans(luma, width: width, height: height, stride: stride,
                                   columns: min(columns, width), rows: min(rows, height))
        defer {
            previousMeans = means
            previousWidth = width
            previousHeight = height
        }
        guard previousWidth == width, previousHeight == height, previousMeans.count == means.count else { return true }

        var changedCells = 0
        for index in means.indices where abs(means[index] - previousMeans[index]) > Self.cellDelta {
            changedCells += 1
        }
        return Double(changedCells) / Double(means.count) > threshold
    }

    /// Mean luma of each cell, row-major. Cell `c` spans pixels `c*width/columns ..< (c+1)*width/columns`.
    private static func cellMeans(_ luma: [UInt8], width: Int, height: Int, stride: Int, columns: Int, rows: Int) -> [Double] {
        var columnOf = [Int](repeating: 0, count: width)
        for column in 0..<columns {
            for x in (column * width / columns)..<((column + 1) * width / columns) { columnOf[x] = column }
        }
        var sums = [Int](repeating: 0, count: columns * rows)
        var counts = [Int](repeating: 0, count: columns * rows)
        luma.withUnsafeBufferPointer { buffer in
            sums.withUnsafeMutableBufferPointer { sums in
                counts.withUnsafeMutableBufferPointer { counts in
                    for row in 0..<rows {
                        let cellBase = row * columns
                        for y in (row * height / rows)..<((row + 1) * height / rows) {
                            let rowStart = y * stride
                            for x in 0..<width {
                                let cell = cellBase + columnOf[x]
                                sums[cell] += Int(buffer[rowStart + x])
                                counts[cell] += 1
                            }
                        }
                    }
                }
            }
        }
        return zip(sums, counts).map { $1 == 0 ? 0 : Double($0) / Double($1) }
    }
}
