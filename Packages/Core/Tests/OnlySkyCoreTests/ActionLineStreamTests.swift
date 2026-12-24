import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private func actions(_ results: [Result<Action, ActionParseError>]) -> [Action?] {
    results.map { try? $0.get() }
}

private func errors(_ results: [Result<Action, ActionParseError>]) -> [ActionParseError] {
    results.compactMap {
        if case .failure(let error) = $0 { return error }
        return nil
    }
}

@Suite("ActionLineStream")
struct ActionLineStreamTests {
    @Test("mandatory: a line split across chunks is emitted when its newline arrives")
    func splitLine() {
        var stream = ActionLineStream()
        let first = stream.feed("press #1\nty")
        #expect(actions(first) == [.press(1)])
        let second = stream.feed("pe \"a\"\n")
        #expect(actions(second) == [.type(element: nil, text: "a")])
        #expect(stream.finish().isEmpty)
    }

    @Test("several lines in one chunk come out in order")
    func severalLines() {
        var stream = ActionLineStream()
        let results = stream.feed("press #1\nkey cmd+s\nscroll down 3\n")
        #expect(actions(results) == [.press(1), .key(chord([.cmd], "s")), .scroll(.down, amount: 3)])
    }

    @Test("no line is emitted before its newline; finish flushes the tail")
    func finishFlushes() {
        var stream = ActionLineStream()
        #expect(stream.feed("do").isEmpty)
        #expect(stream.feed("ne").isEmpty)
        #expect(actions(stream.finish()) == [.done])
        #expect(stream.finish().isEmpty)
    }

    @Test("character-by-character feeding gives the same result")
    func charByChar() {
        let text = "press #1\ntype #2 \"ciao\"\nwait 300\ndone"
        var stream = ActionLineStream()
        var all: [Result<Action, ActionParseError>] = []
        for character in text {
            all += stream.feed(String(character))
        }
        all += stream.finish()
        #expect(actions(all) == [.press(1), .type(element: 2, text: "ciao"), .wait(ms: 300), .done])
    }

    @Test("blank lines are skipped; CRLF is handled")
    func blanksAndCRLF() {
        var stream = ActionLineStream()
        let results = stream.feed("\n\npress #1\r\n   \r\nclick #2\r\n")
        #expect(actions(results) == [.press(1), .clickElement(2)])
    }

    @Test("malformed lines become failures in place and do not stop the stream")
    func malformedInPlace() {
        var stream = ActionLineStream()
        let results = stream.feed("```\nfly #3\npress #\npress #4\n")
        #expect(results.count == 4)
        #expect(errors(results).count == 3)
        #expect(errors(results).contains(.unknownVerb("fly")))
        #expect(actions(results).last == .press(4))
    }

    @Test("a CR split from its LF across chunks is not part of the next line")
    func splitCRLF() {
        var stream = ActionLineStream()
        #expect(actions(stream.feed("press #1\r")).isEmpty)
        #expect(actions(stream.feed("\npress #2\n")) == [.press(1), .press(2)])
    }

    @Test("an over-long line without newline is reported once and discarded up to the next newline")
    func overlongLine() {
        var stream = ActionLineStream()
        let junk = String(repeating: "x", count: ActionLineStream.maxLineLength + 10)
        let first = stream.feed(junk)
        #expect(errors(first).count == 1)
        #expect(errors(first).first?.isMalformed == true)
        #expect(stream.feed(String(repeating: "y", count: 100)).isEmpty)
        #expect(actions(stream.feed("tail\npress #5\n")) == [.press(5)])
        #expect(stream.finish().isEmpty)
    }

    @Test("empty chunks are harmless")
    func emptyChunks() {
        var stream = ActionLineStream()
        #expect(stream.feed("").isEmpty)
        #expect(stream.finish().isEmpty)
    }
}
