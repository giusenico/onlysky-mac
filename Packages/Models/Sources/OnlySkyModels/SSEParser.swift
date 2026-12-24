// OnlySkyModels — incremental server-sent events parser (WHATWG event-stream format).
// Fed with raw byte chunks split anywhere: inside an event, inside a line, between CR and LF,
// inside a multi-byte UTF-8 character. Lines are decoded only once complete.
import Foundation

struct SSEEvent: Equatable, Sendable {
    /// The `event:` field, if any.
    var event: String?
    /// The `data:` lines joined with "\n".
    var data: String
}

struct SSEParser {
    /// Longest event and longest reply, far past any real one: without them a stream that never closes an event fills the memory.
    static let maxEventBytes = 16 * 1024 * 1024
    static let maxReplyBytes = 64 * 1024 * 1024

    private let maxEventBytes: Int
    private let maxReplyBytes: Int
    /// Bytes received in all, and in the complete lines of the event still open.
    private var received = 0
    private var eventBytes = 0

    init(maxEventBytes: Int = Self.maxEventBytes, maxReplyBytes: Int = Self.maxReplyBytes) {
        self.maxEventBytes = maxEventBytes
        self.maxReplyBytes = maxReplyBytes
    }

    private var buffer: [UInt8] = []
    /// Index in `buffer` up to which no line terminator was found yet.
    private var scanned = 0
    private var eventName: String?
    private var dataLines: [String] = []

    /// Throws `ClaudeError.malformedStream` past one of the limits: nothing more can be read then.
    mutating func feed(_ chunk: Data) throws -> [SSEEvent] {
        received += chunk.count
        guard received <= maxReplyBytes else { throw ClaudeError.malformedStream }
        buffer.append(contentsOf: chunk)
        var events: [SSEEvent] = []
        var lineStart = 0
        var index = scanned
        while index < buffer.count {
            let byte = buffer[index]
            if byte == 0x0A {
                try processLine(buffer[lineStart..<index], into: &events)
                index += 1
                lineStart = index
            } else if byte == 0x0D {
                // CR alone or CR LF ends a line; wait for the next byte to tell them apart.
                guard index + 1 < buffer.count else { break }
                try processLine(buffer[lineStart..<index], into: &events)
                index += buffer[index + 1] == 0x0A ? 2 : 1
                lineStart = index
            } else {
                index += 1
            }
        }
        buffer.removeFirst(lineStart)
        scanned = index - lineStart
        guard eventBytes + buffer.count <= maxEventBytes else { throw ClaudeError.malformedStream }
        return events
    }

    /// End of stream. An unterminated last line is incomplete and is dropped; an event whose lines all
    /// arrived but whose closing blank line did not is still dispatched.
    mutating func finish() throws -> [SSEEvent] {
        if buffer.last == 0x0D {
            // A trailing CR is a complete line terminator.
            var events: [SSEEvent] = []
            try processLine(buffer[0..<(buffer.count - 1)], into: &events)
            buffer.removeAll()
            scanned = 0
            return events + dispatchPending()
        }
        buffer.removeAll()
        scanned = 0
        return dispatchPending()
    }

    private mutating func processLine(_ bytes: ArraySlice<UInt8>, into events: inout [SSEEvent]) throws {
        if bytes.isEmpty {
            events += dispatchPending()
            return
        }
        eventBytes += bytes.count
        guard eventBytes <= maxEventBytes else { throw ClaudeError.malformedStream }
        let line = String(decoding: bytes, as: UTF8.self)
        if line.hasPrefix(":") { return } // comment
        let field: Substring
        var value: Substring
        if let colon = line.firstIndex(of: ":") {
            field = line[..<colon]
            value = line[line.index(after: colon)...]
            if value.hasPrefix(" ") { value = value.dropFirst() }
        } else {
            field = line[...]
            value = ""
        }
        switch field {
        case "event": eventName = String(value)
        case "data": dataLines.append(String(value))
        default: break // id, retry and unknown fields are ignored
        }
    }

    private mutating func dispatchPending() -> [SSEEvent] {
        defer {
            eventName = nil
            dataLines = []
            eventBytes = 0
        }
        guard !dataLines.isEmpty else { return [] }
        return [SSEEvent(event: eventName, data: dataLines.joined(separator: "\n"))]
    }
}
