import Foundation
import Testing
@testable import OnlySkyModels

@Suite("SSE parser")
struct SSEParserTests {
    private func parse(_ chunks: [Data]) throws -> [SSEEvent] {
        var parser = SSEParser()
        var events: [SSEEvent] = []
        for chunk in chunks { events += try parser.feed(chunk) }
        events += try parser.finish()
        return events
    }

    @Test("an event split across three chunks is parsed once")
    func splitAcrossThreeChunks() throws {
        let text = SSE.textDelta("ello frien")
        let events = try parse(Data(text.utf8).split(into: 3))
        #expect(events.count == 1)
        #expect(events.first?.event == "content_block_delta")
        #expect(events.first?.data.contains("ello frien") == true)
    }

    @Test("a split inside a multi-byte UTF-8 character is reassembled")
    func splitInsideMultiByteCharacter() throws {
        let text = SSE.textDelta("scorri giù 👍")
        let bytes = Data(text.utf8)
        // Cut in the middle of the four-byte emoji and of the two-byte "ù".
        let emoji = try #require(bytes.range(of: Data("👍".utf8)))
        let accent = try #require(bytes.range(of: Data("ù".utf8)))
        let cuts = [accent.lowerBound + 1, emoji.lowerBound + 2].sorted()
        let chunks = [bytes[..<cuts[0]], bytes[cuts[0]..<cuts[1]], bytes[cuts[1]...]].map { Data($0) }
        let events = try parse(chunks)
        #expect(events.count == 1)
        #expect(events.first?.data.contains("scorri giù 👍") == true)
    }

    @Test("CRLF line endings, also split between CR and LF")
    func crlfLineEndings() throws {
        let text = "event: ping\r\ndata: {\"type\":\"ping\"}\r\n\r\nevent: message_stop\r\ndata: {}\r\n\r\n"
        let bytes = Data(text.utf8)
        let crIndex = bytes.firstIndex(of: 0x0D)!
        let events = try parse([Data(bytes[...crIndex]), Data(bytes[(crIndex + 1)...])])
        #expect(events == [
            SSEEvent(event: "ping", data: "{\"type\":\"ping\"}"),
            SSEEvent(event: "message_stop", data: "{}"),
        ])
    }

    @Test("comment lines are ignored")
    func commentsIgnored() throws {
        let text = ": keep-alive\n\nevent: ping\n: inline comment\ndata: {}\n\n"
        #expect(try parse([Data(text.utf8)]) == [SSEEvent(event: "ping", data: "{}")])
    }

    @Test("several events in one chunk")
    func multipleEventsInOneChunk() throws {
        let text = SSE.ping + SSE.textDelta("a") + SSE.messageStop
        let events = try parse([Data(text.utf8)])
        #expect(events.map(\.event) == ["ping", "content_block_delta", "message_stop"])
    }

    @Test("multi-line data fields are joined with a newline")
    func multiLineData() throws {
        let text = "event: x\ndata: first\ndata:second\n\n"
        #expect(try parse([Data(text.utf8)]) == [SSEEvent(event: "x", data: "first\nsecond")])
    }

    @Test("an unterminated partial line at the end is discarded")
    func partialLineDiscarded() throws {
        let text = SSE.ping + "event: content_block_delta\ndata: {\"type\":\"content_bl"
        let events = try parse([Data(text.utf8)])
        #expect(events.map(\.event) == ["ping"])
    }

    @Test("byte-by-byte delivery yields the same events")
    func byteByByte() throws {
        let text = SSE.textResponse(["Hello", "!"])
        let bytes = Data(text.utf8)
        let oneShot = try parse([bytes])
        let byByte = try parse(bytes.map { Data([$0]) })
        #expect(byByte == oneShot)
        #expect(oneShot.count == 8)
    }
}
