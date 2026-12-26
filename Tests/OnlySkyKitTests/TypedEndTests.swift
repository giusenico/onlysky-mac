// Two «scrivi …» in a row in the same field: one space between them.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Two «scrivi …» in a row")
struct TypedEndTests {
    private static let field = element(6, "AXTextArea", "Messaggio", x: 10, y: 100, width: 300, height: 24, focused: true)

    /// What was typed, sentence after sentence, in the same window.
    private func typed(_ sentences: String..., between: (Harness) -> Void = { _ in }, elements: [UIElement] = [field]) async -> [String] {
        let harness = Harness(mode: .act, reader: FakeReader(Sample.snapshot(elements: elements)))
        for sentence in sentences {
            await harness.run(sentence)
            between(harness)
        }
        #expect(harness.events.failures.isEmpty)
        return harness.actor.performed.compactMap { if case .type(nil, let text) = $0 { text } else { nil } }
    }

    @Test("One space between them, in both languages")
    func space() async {
        #expect(await typed("scrivi ciao Marco", "scrivi come stai", "scrivi domani?") == ["ciao Marco", " come stai", " domani?"])
        #expect(await typed("type hello", "type world") == ["hello", " world"])
    }

    @Test("None before punctuation, nor after what already leaves room", arguments: [
        ("scrivi ciao", "scrivi ?", "?"), ("scrivi ciao", "scrivi !", "!"), ("scrivi l'", "scrivi acqua", "acqua"),
    ])
    func none(first: String, second: String, expected: String) async {
        #expect(await typed(first, second).last == expected)
    }

    @Test("None after a line break")
    func lineBreak() async {
        #expect(await typed("scrivi ciao", "premi invio", "scrivi come stai").last == "come stai")
    }

    @Test("None once the owner did something in between")
    func ownersHands() async {
        #expect(await typed("scrivi ciao", "scrivi come stai", between: { $0.session.receive(.userActivity) }) == ["ciao", "come stai"])
    }

    @Test("None after another action, nor in another field")
    func elsewhere() async {
        #expect(await typed("scrivi ciao", "annulla", "scrivi come stai").last == "come stai")
        let moved = Locked(false)
        let reader = FakeReader { _ in
            Sample.snapshot(elements: [element(6, "AXTextArea", "Messaggio", x: moved.current ? 500 : 10, y: 100, width: 300, height: 24, focused: true)])
        }
        let harness = Harness(mode: .act, reader: reader)
        await harness.run("scrivi ciao")
        moved.withLock { $0 = true }
        await harness.run("scrivi come stai")
        #expect(harness.actor.performed == [.type(element: nil, text: "ciao"), .type(element: nil, text: "come stai")])
    }

    @Test("A field that grew upwards, with another title on its window, is the same one")
    func grown() async {
        let lines = Locked(1.0)
        let reader = FakeReader { _ in
            let height = lines.current * 20
            return Sample.snapshot(
                title: "Chat \(lines.current)", elements: [element(6, "AXTextArea", "Messaggio", x: 10, y: 500 - height, width: 300, height: height, focused: true)]
            )
        }
        let harness = Harness(mode: .act, reader: reader)
        await harness.run("scrivi ciao")
        lines.withLock { $0 = 3 }
        await harness.run("scrivi come stai")
        #expect(harness.actor.performed.last == .type(element: nil, text: " come stai"))
    }
}
