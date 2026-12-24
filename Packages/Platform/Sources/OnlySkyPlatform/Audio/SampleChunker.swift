/// Regroups arbitrary-length sample blocks into fixed-size chunks.
struct SampleChunker {
    let chunkSize: Int
    private var pending: [Float] = []

    init(chunkSize: Int) {
        precondition(chunkSize > 0)
        self.chunkSize = chunkSize
    }

    mutating func append(_ samples: [Float]) -> [[Float]] {
        pending.append(contentsOf: samples)
        guard pending.count >= chunkSize else { return [] }
        let complete = pending.count / chunkSize
        let chunks = (0..<complete).map { Array(pending[($0 * chunkSize)..<(($0 + 1) * chunkSize)]) }
        pending.removeFirst(complete * chunkSize)
        return chunks
    }

    /// The incomplete tail, if any; the chunker is empty afterwards.
    mutating func flush() -> [Float]? {
        guard !pending.isEmpty else { return nil }
        defer { pending.removeAll() }
        return pending
    }
}
