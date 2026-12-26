// An app that shows what is typed a moment later: whatever stops a rewrite, or none, «annulla» gives the owner's text back, and what is said is true.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

/// It shows what is typed `late` readings later, and does things in the order they come; ⌘Z takes back `undoLength` letters, or all that was typed.
private final class LatePage: UIReading, FocusedFieldReading, @unchecked Sendable {
    struct State {
        var head = "", selected = "", tail = "", waiting: [String] = [], late = 0, undoLength = 0
        var past: [(String, String, String)] = []
        /// So many letters go out, and typing fails.
        var typedOnly: Int?
        var text: String { head + selected + tail }

        mutating func arrive() {
            for step in waiting {
                past.append((head, selected, tail))
                head += step
                selected = ""
            }
            waiting = []
        }
    }

    let state: Locked<State>
    let actor: FakeActor
    /// When typing has failed.
    let onStop = Locked<(@Sendable () -> Void)?>(nil)

    init(_ text: String, late: Int, undoLength: Int, typedOnly: Int? = nil) {
        let state = Locked(State(head: text, undoLength: undoLength, typedOnly: typedOnly))
        self.state = state
        actor = FakeActor { [onStop] action, _ in
            var isCut = false
            state.withLock { now in
                switch action {
                case .type(_, let text):
                    let sent = now.typedOnly.map { String(text.prefix($0)) } ?? text
                    isCut = now.typedOnly != nil
                    now.typedOnly = nil
                    let length = now.undoLength == 0 ? max(sent.count, 1) : now.undoLength
                    now.waiting += stride(from: 0, to: sent.count, by: length).map { String(sent.dropFirst($0).prefix(length)) }
                    now.late = late
                    if late == 0 { now.arrive() }
                case .key(let chord):
                    now.arrive()
                    if chord.key == "a" { (now.head, now.selected, now.tail) = ("", now.text, "") }
                    if chord.key == "z", let last = now.past.popLast() { (now.head, now.selected, now.tail) = last }
                    if chord.key == "right" { (now.head, now.selected) = (now.head + now.selected, "") }
                default: break
                }
            }
            guard isCut else { return .ok }
            onStop.current?()
            return .failed("interrotto")
        }
    }

    /// Once all of it is there.
    var text: String {
        state.withLock { now in
            now.arrive()
            return now.text
        }
    }

    func snapshot(maxElements: Int) async throws -> UISnapshot {
        let field = element(2, "AXTextArea", "Messaggio", x: 10, y: 100, width: 300, height: 24, value: state.current.text, focused: true)
        return UISnapshot(appName: "Messaggi", bundleID: "com.apple.MobileSMS", windowTitle: "Anna", elements: [field], takenAt: Date(timeIntervalSince1970: 1_000))
    }

    func focusedField(of bundleID: String, maxCharacters: Int) async -> FocusedFieldRead {
        state.withLock { now in
            defer {
                if !now.waiting.isEmpty {
                    now.late -= 1
                    if now.late <= 0 { now.arrive() }
                }
            }
            return .field(FocusedField(role: "AXTextArea", isEditable: true, selection: now.selected, text: now.text, before: now.head))
        }
    }
}

@Suite("The owner's text is kept — an app that is late")
struct OwnTextLateTests {
    private static let text = "ciao marco come stai"

    private func desk(late: Int, undoLength: Int, typedOnly: Int? = nil) -> (page: LatePage, harness: Harness) {
        let page = LatePage(Self.text, late: late, undoLength: undoLength, typedOnly: typedOnly)
        return (page, rewriting(page, page.actor, ["Ciao Marco, come stai?"]))
    }

    @Test("Double Esc halfway, whatever the app shows by then: said, and «annulla» gives all of it back", arguments: [(0, 3), (2, 3), (3, 0), (6, 3)])
    func escaped(late: Int, undoLength: Int) async {
        let (page, harness) = desk(late: late, undoLength: undoLength, typedOnly: 10)
        page.onStop.withLock { hook in
            hook = { [session = harness.session] in
                session.receive(.userActivity)
                session.receive(.doubleEscape)
            }
        }
        await harness.run("correggi gli errori")
        #expect(page.text != Self.text && harness.events.voiceNotices.contains(Messages.typedInPart))
        await harness.run("annulla")
        #expect(page.text == Self.text)
    }

    @Test("Stopped before the first letter: nothing is said of a part, and nothing stays selected")
    func beforeTheFirst() async {
        let (page, harness) = desk(late: 0, undoLength: 3, typedOnly: 0)
        page.onStop.withLock { hook in hook = { [session = harness.session] in session.receive(.doubleEscape) } }
        await harness.run("correggi gli errori")
        #expect(page.text == Self.text && page.state.current.selected.isEmpty && !harness.events.voiceNotices.contains(Messages.typedInPart))
    }

    @Test("Typed to the end: the app is only late, it changed nothing, and «annulla» gives all of it back", arguments: [2, 5, 8, 20])
    func late(reads: Int) async {
        let (page, harness) = desk(late: reads, undoLength: 3)
        await harness.run("correggi gli errori")
        #expect(harness.events.voiceNotices.isEmpty)
        await harness.run("annulla")
        #expect(page.text == Self.text)
    }
}
