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
    private var buffer: [UInt8] = []
    /// Index in `buffer` up to which no line terminator was found yet.
    private var scanned = 0
    private var eventName: String?
    private var dataLines: [String] = []

    mutating func feed(_ chunk: Data) -> [SSEEvent] {
        buffer.append(contentsOf: chunk)
        var events: [SSEEvent] = []
        var lineStart = 0
        var index = scanned
        while index < buffer.count {
            let byte = buffer[index]
            if byte == 0x0A {
                processLine(buffer[lineStart..<index], into: &events)
                index += 1
                lineStart = index
            } else if byte == 0x0D {
                // CR alone or CR LF ends a line; wait for the next byte to tell them apart.
                guard index + 1 < buffer.count else { break }
                processLine(buffer[lineStart..<index], into: &events)
                index += buffer[index + 1] == 0x0A ? 2 : 1
                lineStart = index
            } else {
                index += 1
            }
        }
        buffer.removeFirst(lineStart)
        scanned = index - lineStart
        return events
    }

    /// End of stream. An unterminated last line is incomplete and is dropped; an event whose lines all
    /// arrived but whose closing blank line did not is still dispatched.
    mutating func finish() -> [SSEEvent] {
        if buffer.last == 0x0D {
            // A trailing CR is a complete line terminator.
            var events: [SSEEvent] = []
            processLine(buffer[0..<(buffer.count - 1)], into: &events)
            buffer.removeAll()
            scanned = 0
            return events + dispatchPending()
        }
        buffer.removeAll()
        scanned = 0
        return dispatchPending()
    }

    private mutating func processLine(_ bytes: ArraySlice<UInt8>, into events: inout [SSEEvent]) {
        if bytes.isEmpty {
            events += dispatchPending()
            return
        }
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
        }
        guard !dataLines.isEmpty else { return [] }
        return [SSEEvent(event: eventName, data: dataLines.joined(separator: "\n"))]
    }
}
