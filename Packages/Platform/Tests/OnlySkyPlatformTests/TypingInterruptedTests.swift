// A text is typed one character at a time, and another app can come to the front half way: the rest is not for it.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("Typing stops when another app comes to the front")
struct TypingInterruptedTests {
    static let other = FrontmostApp(name: "Altro", bundleID: "com.other.app", pid: 200)

    let env: FakeActorEnvironment
    let performer: ActionPerformer

    init() {
        env = FakeActorEnvironment()
        for element in ActionPerformerTests.snapshot.elements { env.targets[element.id] = FakeTarget(from: element) }
        performer = ActionPerformer(environment: env)
    }

    func type(_ text: String, into element: Int? = nil, snapshot: UISnapshot? = ActionPerformerTests.snapshot) async -> ActionOutcome {
        await performer.perform(.type(element: element, text: text), snapshot: snapshot)
    }

    @Test("half way: the rest is not typed, and the outcome says how much was, not that it can all be typed again", arguments: [nil, 4])
    func halfWay(element: Int?) async {
        let env = self.env
        env.onType = { if env.typed.count == 3 { env.frontmost = Self.other } }
        #expect(await type("ciao mondo", into: element) == .failed("l'app in cui scrivevo non risulta più davanti (digitazione interrotta dopo 3 di 10 caratteri)"))
        #expect(env.typedText == "cia")
        #expect(!performer.lastFailureDidNothing && performer.lastRefusal == nil)
    }

    @Test("before the first character: a stale target, as for every other action")
    func beforeTheFirst() async {
        let env = self.env
        env.focusReport = { env.frontmost = Self.other; return FocusReport(relation: .target, secure: false) }
        #expect(await type("ciao", into: 4) == .staleTarget)
        #expect(env.typed.isEmpty)
        #expect(performer.lastRefusal == ActionPerformer.otherApp)
    }

    @Test("an app in front that cannot be read any more stops it too: what cannot be checked is not typed into")
    func unknown() async {
        let env = self.env
        env.onType = { env.frontmost = nil }
        #expect(await type("ciao") == ActionPerformer.otherAppInterrupted(sent: 1, of: 4))
        #expect(env.typedText == "c")
    }

    @Test("without a table there is no app to compare with")
    func noTable() async {
        let env = self.env
        env.onType = { env.frontmost = Self.other }
        #expect(await type("ciao", snapshot: nil) == .ok)
        #expect(env.typedText == "ciao")
    }

    /// Characters 4 ms apart, live reads of `readMs` each; how many reads were made, and the time they took against the rest.
    private func typeLong(readMs: Double, count: Int = 500) async -> (outcome: ActionOutcome, reads: Int, slowdown: Double) {
        let env = self.env
        var reads = 0
        env.onFrontmostRead = { reads += 1; env.clock += readMs / 1000 }
        env.onType = { env.clock += 0.004 }
        let outcome = await type(String(repeating: "a", count: count))
        return (outcome, reads, Double(reads) * readMs / (Double(count) * 4))
    }

    @Test("the app in front is read live before every character when it answers quickly")
    func quickReads() async {
        let (outcome, reads, _) = await typeLong(readMs: 0.5)
        #expect(outcome == .ok)
        #expect(reads >= 500)
    }

    @Test("an app slow to answer makes a long text at most a quarter slower", arguments: [2.0, 10, 50])
    func slowReads(readMs: Double) async {
        let (outcome, reads, slowdown) = await typeLong(readMs: readMs)
        #expect(outcome == .ok)
        #expect(reads > 1 && slowdown <= 0.3)
    }

    @Test("between two live reads, a change that NSWorkspace knows of is enough to read again at once")
    func workspaceChange() async {
        let env = self.env
        env.onFrontmostRead = { env.clock += 0.05 }
        env.onType = {
            env.clock += 0.004
            if env.typed.count == 5 { (env.frontmost, env.workspaceFrontmost) = (Self.other, Self.other) }
        }
        #expect(await type("ciao mondo") == ActionPerformer.otherAppInterrupted(sent: 5, of: 10))
        #expect(env.typedText == "ciao ")
    }

    @Test("NSWorkspace alone decides nothing: it is frozen without a main run loop, and does not know of panels such as Spotlight's")
    func workspaceAlone() async {
        env.workspaceFrontmost = Self.other
        #expect(await type("ciao") == .ok)
        #expect(env.typedText == "ciao")
    }
}
