// The panel of a send says what the click does: the text in the field whole, or that it cannot be read; and what was read there is what is sent.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

/// A chat with a text in its box: the table has the beginning of it, as the platform's does, and Accessibility all of it when it is asked.
final class BoxedChat: UIReading, FocusedFieldReading, @unchecked Sendable {
    struct Box {
        var text: String? = ""
        /// What Accessibility says of the field itself; false: nothing.
        var tells = true
        var isSecure = false
        /// The table has the field.
        var isListed = true
        /// A button «Invia» at `BoxedChat.button`.
        var hasButton = false
        var bundleID = "org.whispersystems.signal-desktop"
        var label = "Messaggio"
        var title = "Marta"
    }

    static let button = CGPoint(x: 760, y: 712)
    let box: Locked<Box>
    /// How many times the field was read.
    let reads = Locked(0)

    init(_ text: String?, _ change: (inout Box) -> Void = { _ in }) {
        var box = Box(text: text)
        change(&box)
        self.box = Locked(box)
    }

    func snapshot(maxElements: Int) async throws -> UISnapshot {
        let now = box.current
        let shown = now.text.map { text in
            let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return line.count > 200 ? line.prefix(199) + "…" : line
        }
        let field = UIElement(id: 1, role: "AXTextArea", label: now.label, value: shown, frame: CGRect(x: 300, y: 700, width: 400, height: 24), enabled: true, focused: true, secure: false)
        let attach = UIElement(id: 2, role: "AXButton", label: "Allega", value: nil, frame: CGRect(x: 100, y: 700, width: 30, height: 24), enabled: true, focused: false, secure: false)
        let send = UIElement(id: 3, role: "AXButton", label: "Invia", value: nil, frame: CGRect(x: 740, y: 700, width: 40, height: 24), enabled: true, focused: false, secure: false)
        return UISnapshot(appName: "Signal", bundleID: now.bundleID, windowTitle: now.title, elements: (now.isListed ? [field, attach] : [attach]) + (now.hasButton ? [send] : []), takenAt: Date(timeIntervalSince1970: 1_000))
    }

    func focusedField(of bundleID: String, maxCharacters: Int) async -> FocusedFieldRead {
        reads.withLock { $0 += 1 }
        let now = box.current
        guard now.tells, now.bundleID == bundleID else { return .unknown }
        return .field(FocusedField(role: "AXTextArea", isSecure: now.isSecure, isEditable: !now.isSecure, text: now.text.flatMap { $0.count <= maxCharacters ? $0 : nil }))
    }
}

/// The owner clicks, and while each panel is up the text becomes the next one.
final class ChangingOwner: ConfirmationAsking {
    let asked = Locked<[ConfirmationRequest]>([])
    private let chat: BoxedChat, texts: [String]

    init(_ chat: BoxedChat, _ texts: [String]) { (self.chat, self.texts) = (chat, texts) }

    func confirm(_ request: ConfirmationRequest) async -> ConfirmationReply {
        asked.withLock { $0.append(request) }
        let count = asked.current.count
        if count <= texts.count { chat.box.withLock { $0.text = texts[count - 1] } }
        return .approved
    }
}

@Suite("The panel of a send says what the click does")
struct ApprovedSendTextTests {
    private static let send = Action.key(KeyChord(modifiers: [], key: "return")), summary = "Invio il messaggio a Marta"
    /// 1.100 characters.
    private static let long = String(repeating: "Ci vediamo alle otto. ", count: 50)

    private func run(_ chat: BoxedChat, _ steps: [FakePlanner.Step], owner: ChangingOwner? = nil) async -> Harness {
        let harness = Harness(
            mode: .act, confirm: true, gate: SafetyGate(policy: SafetyPolicy(profile: .relaxed)),
            escalation: testEscalation(FakePlanner(steps), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: FakeCapturer(frame: PlannerSample.frame), wiring: { deps in
                deps.ui = chat
                if let owner { deps.confirmer = owner }
            }
        )
        await harness.session.handle(utterance: Sample.modelUtterance)
        return harness
    }

    private func change(_ chat: BoxedChat, _ text: String?) -> [FakePlanner.Step] { [.call { chat.box.withLock { $0.text = text } }, .perform(.wait(ms: 1))] }

    @Test("A field that cannot be read, an empty one, none at all: asked once, and that the text is not seen is said", arguments: [
        BoxedChat(nil), BoxedChat(""), BoxedChat(nil) { $0.tells = false }, BoxedChat("Ciao") { ($0.isListed, $0.tells) = (false, false) },
    ])
    func unread(chat: BoxedChat) async {
        let harness = await run(chat, [.confirmAt(Self.summary, nil), .perform(Self.send)])
        #expect(harness.confirmer.asked.map(\.sentRead) == [.nothing] && harness.confirmer.asked.first?.sentText == nil)
        #expect(harness.actor.performed == [Self.send])
    }

    @Test("A text that was not there to be read, and is at the Return: asked again, with it")
    func readLater() async {
        let chat = BoxedChat(nil)
        let harness = await run(chat, [.confirmAt(Self.summary, nil)] + change(chat, "Ti odio") + [.perform(Self.send)])
        #expect(harness.confirmer.asked.map(\.sentText) == [nil, "Ti odio"] && harness.confirmer.asked.last?.sentRead == .whole)
        #expect(harness.confirmer.asked.last?.action == Self.send && harness.actor.performed.last == Self.send)
    }

    @Test("A long text the turn did not write is shown whole, once, with its lines")
    func whole() async {
        let text = Self.long + "\nPS: ti restituisco tutto."
        let harness = await run(BoxedChat(text), [.confirmAt(Self.summary, nil), .perform(Self.send)])
        #expect(harness.confirmer.asked.map(\.sentText) == [text] && harness.confirmer.asked.first?.sentRead == .whole)
        #expect(harness.actor.performed == [Self.send])
    }

    @Test("Changed far beyond what the table has of it: asked again, with the text as it is now")
    func changedFurtherOn() async {
        let chat = BoxedChat(Self.long + "Vengo.")
        let harness = await run(chat, [.confirmAt(Self.summary, nil)] + change(chat, Self.long + "Non vengo.") + [.perform(Self.send)])
        #expect(harness.confirmer.asked.map(\.sentText) == [Self.long + "Vengo.", Self.long + "Non vengo."])
    }

    @Test("The button that sends, approved by its name: another text is asked about again, the same one is not")
    func byButton() async {
        let click = Action.clickPoint(x: 760, y: 712)
        let same = await run(BoxedChat(Self.long) { $0.hasButton = true }, [.confirmAt(Self.summary, BoxedChat.button), .perform(click)])
        #expect(same.confirmer.asked.map(\.sentText) == [Self.long] && same.actor.performed == [click])
        let chat = BoxedChat(Self.long) { $0.hasButton = true }
        let other = await run(chat, [.confirmAt(Self.summary, BoxedChat.button), .call { chat.box.withLock { $0.text = Self.long + "Ti odio" } }, .perform(click)])
        #expect(other.confirmer.asked.map(\.sentText) == [Self.long, Self.long + "Ti odio"] && other.actor.performed == [click])
    }

    @Test("The button that sends, however the summary says it: its text is shown, and compared; the key is another action", arguments: [
        "Confermo l'invio del messaggio a Marta", "I'll click the Send button in the chat with Marta",
    ])
    func byButtonOnly(summary: String) async {
        let click = Action.clickPoint(x: 760, y: 712)
        let same = await run(BoxedChat(Self.long) { $0.hasButton = true }, [.confirmAt(summary, BoxedChat.button), .perform(click)])
        #expect(same.confirmer.asked.map(\.sentText) == [Self.long] && same.confirmer.asked.first?.sentRead == .whole && same.actor.performed == [click])
        let chat = BoxedChat(Self.long) { $0.hasButton = true }
        let other = await run(chat, [.confirmAt(summary, BoxedChat.button), .call { chat.box.withLock { $0.text = "Ti odio" } }, .perform(click)])
        #expect(other.confirmer.asked.map(\.sentText) == [Self.long, "Ti odio"] && other.actor.performed == [click])
        let key = await run(BoxedChat("Ciao") { $0.hasButton = true }, [.confirmAt(summary, BoxedChat.button), .perform(Self.send)])
        #expect(key.confirmer.asked.count == 2)
    }

    @Test("Where the safety checks ask nothing, what was approved is compared all the same; with no panel nothing is asked")
    func whereNothingIsAsked() async {
        func comment(_ text: String) -> BoxedChat { BoxedChat(text) { ($0.bundleID, $0.label) = ("com.apple.Safari", "Commento") } }
        #expect(await run(comment("Bello"), [.perform(Self.send)]).confirmer.asked.isEmpty)
        let same = await run(comment("Bello"), [.confirmAt("Invio il commento", nil), .perform(Self.send)])
        #expect(same.confirmer.asked.map(\.sentText) == ["Bello"] && same.actor.performed == [Self.send])
        let chat = comment("Bello")
        let other = await run(chat, [.confirmAt("Invio il commento", nil)] + change(chat, "Brutto") + [.perform(Self.send)])
        #expect(other.confirmer.asked.map(\.sentText) == ["Bello", "Brutto"] && other.actor.performed.last == Self.send)
        // Another key is not that send.
        let moved = comment("Bello"), down = Action.key(KeyChord(modifiers: [], key: "down"))
        #expect(await run(moved, [.confirmAt("Invio il commento", nil)] + change(moved, "Brutto") + [.perform(down)]).confirmer.asked.count == 1)
    }

    @Test("Left out only when the summary quotes it, or it is all that follows the colon", arguments: [
        ("domani", "Scrivo a Marta per la cena di domani e invio il messaggio", false), ("domani", "Invio «domani» a Marta", true), ("domani", "Invio «cena domani» a Marta", false),
        ("ok 😡", "Invio «ok» a Marta", false), ("Vieni?", "Invio «vieni» a Marta", false), ("ok", "Rispondo \"ok\" a Marta", true),
        ("ci vediamo alle otto", "Invio a Marta: Ci vediamo alle otto", true), ("alle otto", "Invio a Marta: ci vediamo alle otto", false),
        ("Vengo", "Cambio «Vengo» in «Non vengo» e invio il messaggio", false), ("Vengo", "Invio il messaggio, da «Vengo» a «Non ven…", false),
        // The summary has every word of it, and says something else.
        ("ci vediamo alle otto", "Invio a Marta «Non ci vediamo alle otto»", false), ("ci vediamo domani alle otto", "Invio a Marta: ci vediamo domani alle otto e mezza", false),
        ("I will pay you tomorrow", "Send Marta “I don't think I will pay you tomorrow”", false),
    ])
    func leftOut(text: String, summary: String, isSaid: Bool) async {
        let harness = await run(BoxedChat(text), [.confirmAt(summary, nil), .perform(Self.send)])
        #expect(harness.confirmer.asked.map(\.sentText) == [isSaid ? nil : text] && harness.confirmer.asked.first?.sentRead == .whole)
    }

    @Test("Changed again while the second panel was up: asked once more, then it stops and says so")
    func changedUnderTheSecondPanel() async {
        for (texts, isSent) in [(["B", "C"], true), (["B", "C", "D"], false)] {
            let chat = BoxedChat("A"), owner = ChangingOwner(chat, texts)
            let harness = await run(chat, [.confirmAt(Self.summary, nil), .perform(Self.send)], owner: owner)
            #expect(owner.asked.current.map(\.sentText) == ["A", "B", "C"] && harness.actor.performed == (isSent ? [Self.send] : []))
            #expect("\(harness.journal.records)".contains("cambia ancora") == !isSent)
        }
        let chat = BoxedChat("A"), owner = ChangingOwner(chat, ["B"])
        #expect(await run(chat, [.confirmAt(Self.summary, nil), .perform(Self.send)], owner: owner).actor.performed == [Self.send] && owner.asked.current.count == 2)
    }

    @Test("A send no panel announced: the safety checks' own panel shows the text, or says that it sees none, and compares it too")
    func theGatesOwnPanel() async {
        let harness = await run(BoxedChat("Ti licenzio"), [.perform(Self.send)])
        #expect(harness.confirmer.asked.map(\.sentText) == ["Ti licenzio"] && harness.confirmer.asked.first?.sentRead == .whole && harness.actor.performed == [Self.send])
        #expect(!"\(harness.journal.records) \(harness.journal.details)".contains("licenzio"))
        let blind = await run(BoxedChat(nil), [.perform(Self.send)])
        #expect(blind.confirmer.asked.map(\.sentRead) == [.nothing] && blind.actor.performed == [Self.send])
        for (before, after) in [("Ti licenzio", "Ti assumo"), (nil, "Ti assumo")] as [(String?, String)] {
            let chat = BoxedChat(before), owner = ChangingOwner(chat, [after])
            let changed = await run(chat, [.perform(Self.send)], owner: owner)
            #expect(owner.asked.current.map(\.sentText) == [before, after] && changed.actor.performed == [Self.send])
        }
    }

    @Test("Nor does a click on the button that sends go without its text, where the safety checks ask because of its name")
    func theGatesOwnPanelOfAButton() async {
        let click = Action.clickPoint(x: 760, y: 712)
        let harness = await run(BoxedChat("Ti licenzio") { ($0.hasButton, $0.bundleID) = (true, "com.apple.mail") }, [.perform(click)])
        #expect(harness.confirmer.asked.map(\.sentText) == ["Ti licenzio"] && harness.confirmer.asked.first?.sentRead == .whole && harness.actor.performed == [click])
    }

    @Test("The same text read in two ways, or not at all the second time, is asked about once; another one is not the same")
    func readInTwoWays() async {
        let summary = Self.summary
        func asked(_ tells: Bool, _ change: @escaping @Sendable (inout BoxedChat.Box) -> Void) async -> Int {
            let chat = BoxedChat(Self.long) { $0.tells = tells }
            return await run(chat, [.confirmAt(summary, nil), .call { chat.box.withLock { change(&$0) } }, .perform(.wait(ms: 1)), .perform(Self.send)]).confirmer.asked.count
        }
        #expect(await asked(true) { $0.tells = false } == 1)
        #expect(await asked(false) { $0.tells = true } == 1)
        #expect(await asked(true) { ($0.tells, $0.text) = (false, nil) } == 1)
        let other = "Non " + Self.long
        #expect(await asked(true) { ($0.tells, $0.text) = (false, other) } == 2)
        #expect(await asked(false) { ($0.tells, $0.text) = (true, other) } == 2)
    }

    @Test("A count of what is unread in the title is not another window")
    func unreadInTheTitle() async {
        let chat = BoxedChat("Ciao") { $0.title = "(2) WhatsApp" }
        let harness = await run(chat, [.confirmAt(Self.summary, nil), .call { chat.box.withLock { $0.title = "(3) WhatsApp" } }, .perform(.wait(ms: 1)), .perform(Self.send)])
        #expect(harness.confirmer.asked.count == 1 && harness.actor.performed.last == Self.send)
        let other = BoxedChat("Ciao") { $0.title = "(2) WhatsApp" }
        let elsewhere = await run(other, [.confirmAt(Self.summary, nil), .call { other.box.withLock { $0.title = "Luca" } }, .perform(.wait(ms: 1)), .perform(Self.send)])
        #expect(elsewhere.confirmer.asked.count == 2)
    }

    @Test("Words of this turn that open a longer text: the rest is shown too")
    func opened() async {
        let chat = BoxedChat("")
        let harness = await run(chat, [.perform(.type(element: nil, text: "Va bene")), .call { chat.box.withLock { $0.text = "Va bene " + Self.long } }, .confirmAt(Self.summary, nil), .perform(Self.send)])
        #expect(harness.confirmer.asked.map(\.sentText) == ["Va bene " + Self.long] && harness.confirmer.asked.first?.sentRead == .whole)
    }

    @Test("Where only the table can be read, that the rest is not seen is said")
    func beginning() async {
        let harness = await run(BoxedChat(Self.long) { $0.tells = false }, [.confirmAt(Self.summary, nil), .perform(Self.send)])
        #expect(harness.confirmer.asked.map(\.sentRead) == [.beginning] && harness.confirmer.asked.first?.sentText?.count == 200)
        // What the turn wrote is known further than the table goes.
        let chat = BoxedChat("") { $0.tells = false }
        let own = await run(chat, [.perform(.type(element: nil, text: Self.long)), .call { chat.box.withLock { $0.text = Self.long } }, .confirmAt(Self.summary, nil)])
        #expect(own.confirmer.asked.map(\.sentText) == [Self.long] && own.confirmer.asked.first?.sentRead == .beginning)
    }

    @Test("The summary that has it all is enough; one that sends nothing tells nothing of a send")
    func said() async {
        let said = await run(BoxedChat("Ciao!"), [.confirmAt("Invio «Ciao!» a Marta", nil), .perform(Self.send)])
        #expect(said.confirmer.asked.map(\.sentRead) == [.whole] && said.confirmer.asked.first?.sentText == nil)
        let other = await run(BoxedChat("Ciao!"), [.confirmAt("Chiudo la finestra", nil)])
        #expect(other.confirmer.asked.count == 1 && other.confirmer.asked.first?.sentRead == nil)
    }

    @Test("Never of a password nor of an app OnlySky keeps out of, and never in the journal")
    func kept() async throws {
        let password = await run(BoxedChat("segreto") { ($0.isListed, $0.isSecure) = (false, true) }, [.confirmAt(Self.summary, nil)])
        #expect(password.confirmer.asked.first?.sentText == nil && password.confirmer.asked.first?.sentRead == .nothing)
        let excluded = try #require(SafetyPolicy().excludedBundleIDs.sorted().first)
        let chat = BoxedChat("segreto") { $0.bundleID = excluded }
        let vault = await run(chat, [.confirmAt(Self.summary, nil), .perform(Self.send)])
        #expect(vault.confirmer.asked.allSatisfy { $0.sentText == nil } && chat.reads.current == 0 && vault.actor.performed.isEmpty)
        let harness = await run(BoxedChat(Self.long + "Parola-chiave"), [.confirmAt(Self.summary, nil), .perform(Self.send)])
        #expect(harness.confirmer.asked.first?.sentText?.hasSuffix("Parola-chiave") == true)
        #expect(!harness.journal.records.isEmpty && !"\(harness.journal.records) \(harness.journal.details)".contains("Parola-chiave"))
    }
}
