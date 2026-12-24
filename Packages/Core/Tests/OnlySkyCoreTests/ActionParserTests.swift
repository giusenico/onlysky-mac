import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

@Suite("ActionParser.parse — mandatory table")
struct ActionParserTableTests {
    @Test("parses each documented form", arguments: [
        ("press #12", Action.press(12)),
        ("click 640 360", Action.clickPoint(x: 640, y: 360)),
        ("type #7 \"ciao \\\"mondo\\\"\"", Action.type(element: 7, text: "ciao \"mondo\"")),
        ("key cmd+shift+s", Action.key(KeyChord(modifiers: [.cmd, .shift], key: "s"))),
        ("scroll down 3", Action.scroll(.down, amount: 3)),
    ])
    func table(_ line: String, _ expected: Action) throws {
        #expect(try ActionParser.parse(line) == expected)
    }

    @Test("tolerates markdown prefixes", arguments: ["- press #3", "`press #3`", "1. press #3"])
    func markdownPrefixes(_ line: String) throws {
        #expect(try ActionParser.parse(line) == .press(3))
    }

    @Test("unknown verb throws .unknownVerb with the verb")
    func unknownVerb() {
        #expect(parseError("fly #3") == .unknownVerb("fly"))
    }

    @Test("press # throws .malformed")
    func pressWithoutID() {
        #expect(parseError("press #")?.isMalformed == true)
    }
}

@Suite("ActionParser.parse — every verb and edge cases")
struct ActionParserVerbTests {
    @Test("every verb of the action language", arguments: [
        ("press #12", Action.press(12)),
        ("click #12", Action.clickElement(12)),
        ("click 640 360", Action.clickPoint(x: 640, y: 360)),
        ("type #7 \"testo\"", Action.type(element: 7, text: "testo")),
        ("type \"testo\"", Action.type(element: nil, text: "testo")),
        ("key cmd+s", Action.key(KeyChord(modifiers: [.cmd], key: "s"))),
        ("scroll down 3", Action.scroll(.down, amount: 3)),
        ("scroll up 1", Action.scroll(.up, amount: 1)),
        ("scroll left 2", Action.scroll(.left, amount: 2)),
        ("scroll right 4", Action.scroll(.right, amount: 4)),
        ("open \"Safari\"", Action.open(app: "Safari")),
        ("wait 300", Action.wait(ms: 300)),
        ("say \"fatto\"", Action.say("fatto")),
        ("ask \"quale file?\"", Action.ask("quale file?")),
        ("escalate", Action.escalate),
        ("done", Action.done),
    ])
    func verbs(_ line: String, _ expected: Action) throws {
        #expect(try ActionParser.parse(line) == expected)
    }

    @Test("verbs are case-insensitive and extra spaces are tolerated", arguments: [
        ("PRESS #3", Action.press(3)),
        ("  press   #3  ", Action.press(3)),
        ("\tclick\t10\t20", Action.clickPoint(x: 10, y: 20)),
        ("Scroll Down 3", Action.scroll(.down, amount: 3)),
        ("press #3\r", Action.press(3)),
        ("Done", Action.done),
    ])
    func caseAndSpaces(_ line: String, _ expected: Action) throws {
        #expect(try ActionParser.parse(line) == expected)
    }

    @Test("more markdown wrappers", arguments: [
        "* press #3", "+ press #3", "• press #3", "2) press #3", "10. press #3", "> press #3",
        "```press #3```", "- `press #3`", "1. `press #3`", "`1. press #3`",
    ])
    func moreMarkdown(_ line: String) throws {
        #expect(try ActionParser.parse(line) == .press(3))
    }

    @Test("empty and whitespace-only lines throw .empty", arguments: ["", "   ", "\t\n", "``", "- "])
    func empty(_ line: String) {
        #expect(parseError(line) == .empty)
    }

    @Test("malformed lines", arguments: [
        "press", "press 12", "press #abc", "press #-1", "press #12 extra", "press # 12",
        "press #99999999999999999999",
        "click", "click #", "click 640", "click 640 360 7", "click 640.5 360", "click a b",
        "type", "type #7", "type hello", "type \"unterminated", "type \"a\" trailing", "type #x \"a\"",
        "key", "key cmd+", "key cmd+shift", "key cmd+nonsense", "key hyper+s",
        "scroll", "scroll sideways 3", "scroll down -3", "scroll down 0", "scroll down three",
        "open", "open Safari", "open \"\"",
        "wait", "wait -5", "wait soon", "wait 1.5",
        "say", "say hi", "ask",
        "escalate now", "done!",
    ])
    func malformed(_ line: String) {
        #expect(parseError(line)?.isMalformed == true, "expected .malformed for \(line)")
    }

    @Test("malformed carries the offending line")
    func malformedPayload() {
        #expect(parseError("press #") == .malformed("press #"))
        #expect(parseError("- key cmd+") == .malformed("key cmd+"))
    }

    @Test("unknown verb keeps the verb as written")
    func unknownVerbAsWritten() {
        #expect(parseError("Fly #3") == .unknownVerb("Fly"))
        #expect(parseError("- tap #3") == .unknownVerb("tap"))
        #expect(parseError("Here are the actions:") == .unknownVerb("Here"))
    }

    @Test("quoted text escapes", arguments: [
        ("type \"a\\\\b\"", "a\\b"),
        // \n, \t, \r and other control characters in type text are malformed (TypedTextRiskTests).
        ("type \"C:\\Users\"", "C:\\Users"),
        ("type \"\"", ""),
        ("type \"  spazi  \"", "  spazi  "),
        ("type \"città è più 🚀\"", "città è più 🚀"),
        ("type “virgolette tipografiche”", "virgolette tipografiche"),
    ])
    func escapes(_ line: String, _ text: String) throws {
        #expect(try ActionParser.parse(line) == .type(element: nil, text: text))
    }

    @Test("an escaped quote at the end leaves the string unterminated")
    func escapedClosingQuote() {
        #expect(parseError("type \"abc\\\"")?.isMalformed == true)
    }

    @Test("long text up to the cap is accepted (2000 characters)")
    func longText() throws {
        let text = String(repeating: "abc ", count: 500)
        #expect(try ActionParser.parse("type \"\(text)\"") == .type(element: nil, text: text))
    }

    @Test("click coordinates may be negative (displays left of the main one)")
    func negativeCoordinates() throws {
        #expect(try ActionParser.parse("click -100 20") == .clickPoint(x: -100, y: 20))
    }

    @Test("scroll without amount defaults to 3")
    func scrollDefault() throws {
        #expect(try ActionParser.parse("scroll down") == .scroll(.down, amount: 3))
    }

    @Test("huge scroll amounts are clamped to the maximum")
    func scrollClamp() throws {
        #expect(try ActionParser.parse("scroll down 1000") == .scroll(.down, amount: ActionParser.maxScrollAmount))
        #expect(try ActionParser.parse("scroll up 99999999999999999999") == .scroll(.up, amount: ActionParser.maxScrollAmount))
    }

    @Test("huge waits are clamped to the maximum; zero is allowed")
    func waitClamp() throws {
        #expect(try ActionParser.parse("wait 600000") == .wait(ms: ActionParser.maxWaitMs))
        #expect(try ActionParser.parse("wait 99999999999999999999") == .wait(ms: ActionParser.maxWaitMs))
        #expect(try ActionParser.parse("wait 0") == .wait(ms: 0))
    }
}

@Suite("ActionParser.parseChord")
struct ParseChordTests {
    @Test("modifiers and keys", arguments: [
        ("cmd+s", chord([.cmd], "s")),
        ("cmd+shift+s", chord([.cmd, .shift], "s")),
        ("shift+cmd+S", chord([.cmd, .shift], "s")),
        ("ctrl+alt+fn+delete", chord([.ctrl, .alt, .fn], "delete")),
        ("return", chord([], "return")),
        ("cmd++", chord([.cmd], "+")),
        ("cmd+-", chord([.cmd], "-")),
        ("cmd+=", chord([.cmd], "=")),
        ("ctrl+tab", chord([.ctrl], "tab")),
        ("cmd+[", chord([.cmd], "[")),
        ("f5", chord([], "f5")),
        ("cmd+1", chord([.cmd], "1")),
        (" cmd + s ", chord([.cmd], "s")),
    ])
    func chords(_ text: String, _ expected: KeyChord) throws {
        #expect(try ActionParser.parseChord(text) == expected)
    }

    @Test("modifier and key aliases are canonicalised", arguments: [
        ("command+option+control+s", chord([.cmd, .alt, .ctrl], "s")),
        ("⌘⇧+s", chord([.cmd, .shift], "s")),
        ("⌘+⌥+⌃+s", chord([.cmd, .alt, .ctrl], "s")),
        ("opt+enter", chord([.alt], "return")),
        ("esc", chord([], "escape")),
        ("cmd+backspace", chord([.cmd], "delete")),
        ("pgdn", chord([], "pagedown")),
        ("arrowup", chord([], "up")),
        ("spacebar", chord([], "space")),
        ("plus", chord([], "+")),
        ("+", chord([], "+")),
    ])
    func aliases(_ text: String, _ expected: KeyChord) throws {
        #expect(try ActionParser.parseChord(text) == expected)
    }

    @Test("invalid chords throw .malformed", arguments: ["", "  ", "cmd+", "cmd", "cmd+shift", "cmd+nonsense", "hyper+s", "cmd+s+t", "f99", "f0"])
    func invalid(_ text: String) {
        do {
            _ = try ActionParser.parseChord(text)
            Issue.record("expected an error for '\(text)'")
        } catch let error as ActionParseError {
            #expect(error.isMalformed)
        } catch {
            Issue.record("unexpected error \(error)")
        }
    }
}

@Suite("ActionParser.render")
struct ActionRenderTests {
    static let canonicalLines = [
        "press #12", "click #12", "click 640 360", "type #7 \"testo\"", "type \"testo\"",
        "key cmd+s", "key cmd+shift+s", "key return", "scroll down 3", "scroll left 1", "open \"Safari\"",
        "wait 300", "say \"fatto\"", "ask \"quale file?\"", "escalate", "done",
        "type #7 \"ciao \\\"mondo\\\"\"", "type \"a\\\\b c\"", "key cmd++", "click -5 7",
    ]

    @Test("render(parse(x)) == x for every verb", arguments: canonicalLines)
    func lineRoundTrip(_ line: String) throws {
        #expect(ActionParser.render(try ActionParser.parse(line)) == line)
    }

    static let actions: [Action] = [
        .press(0), .clickElement(149), .clickPoint(x: 0, y: 0), .clickPoint(x: -1280, y: 719),
        .type(element: 7, text: "ciao \"mondo\""), .type(element: nil, text: ""),
        .type(element: nil, text: "back\\slash \\\" mixed"), .type(element: 3, text: "riga1 riga2 fine"),
        .type(element: nil, text: "emoji 🚀👩‍👩‍👧 e accenti àèìòù"), .type(element: nil, text: "trailing backslash \\"),
        .key(chord([.cmd, .shift, .alt, .ctrl, .fn], "f12")), .key(chord([], "escape")), .key(chord([.cmd], "+")), .key(chord([], "+")),
        .scroll(.up, amount: 1), .scroll(.down, amount: ActionParser.maxScrollAmount), .scroll(.right, amount: 7),
        .open(app: "Visual Studio Code"), .open(app: "Nome \"strano\""), .wait(ms: 0), .wait(ms: ActionParser.maxWaitMs),
        .say("fatto!"), .ask("quale file?\nprimo o secondo"), .escalate, .done,
    ]

    @Test("parse(render(a)) == a for valid actions", arguments: actions)
    func actionRoundTrip(_ action: Action) throws {
        let line = ActionParser.render(action)
        #expect(!line.contains("\n"), "rendered line must be a single line: \(line)")
        #expect(try ActionParser.parse(line) == action)
    }

    @Test("modifiers render in canonical order")
    func modifierOrder() {
        #expect(ActionParser.render(.key(chord([.fn, .ctrl, .alt, .shift, .cmd], "k"))) == "key cmd+shift+alt+ctrl+fn+k")
    }
}
