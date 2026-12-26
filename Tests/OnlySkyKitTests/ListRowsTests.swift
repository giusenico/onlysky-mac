// The same buttons in every row of a list (`ListRows`): a number is of the row it was drawn on, whatever comes in, goes or changes place
// before it is said. The click lands on that row or nowhere.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

/// Mails, 40 points each: the sender, what is written after a «/» as the subject, then two buttons. «Marta#2» is another mail of the same sender,
/// and nothing on the screen says so.
func mails(_ rows: [String], from top: Double = 0, archive: String = "Archivia", delete: String = "Elimina") -> [UIElement] {
    rows.enumerated().flatMap { index, row -> [UIElement] in
        let (y, id) = (top + Double(index * 40), index * 4 + 1)
        let words = row.prefix { $0 != "#" }.split(separator: "/").map(String.init)
        return [element(id, "AXStaticText", words[0], x: 0, y: y, width: 200, height: 20)]
            + (words.count > 1 ? [element(id + 1, "AXStaticText", words[1], x: 210, y: y, width: 150, height: 20)] : [])
            + [element(id + 2, "AXButton", archive, x: 400, y: y, width: 24, height: 24), element(id + 3, "AXButton", delete, x: 428, y: y, width: 24, height: 24)]
    }
}

func mailTable(_ elements: [UIElement]) -> UISnapshot {
    UISnapshot(appName: "Posta", bundleID: "com.example.mail", windowTitle: "Posta", elements: elements, takenAt: Date(timeIntervalSince1970: 1))
}

/// What stands around the list and stays where it is while the rows move.
enum Around: CaseIterable, Sendable {
    case nothing, heading, sidebar, group

    var elements: [UIElement] {
        switch self {
        case .nothing: []
        case .heading: [element(901, "AXStaticText", "In arrivo", x: 0, y: -24, width: 200, height: 20)]
        case .sidebar: ["Arrivo", "Inviata", "Bozze", "Cestino", "Archivio"].enumerated().map { element(910 + $0, "AXStaticText", $1, x: -160, y: Double($0 * 38), width: 150, height: 20) }
        case .group: [element(930, "AXGroup", "Messaggi", x: 0, y: 0, width: 460, height: 200)]
        }
    }
}

@Suite("Numbers: the same buttons in every row")
struct ListRowsTests {
    struct Change: Sendable, CustomTestStringConvertible {
        let before: [String], row: Int, after: [String]
        /// It is found, when nothing stands around the list.
        let isFound: Bool

        init(_ before: [String], _ row: Int, _ after: [String], found: Bool) { (self.before, self.row, self.after, isFound) = (before, row, after, found) }

        var testDescription: String { "\(before) → \(after)" }
    }

    static let changes: [Change] = [
        Change(["Marta", "Luca"], 0, ["Marta", "Luca"], found: true), Change(["Marta", "Marta#2", "Luca"], 1, ["Marta", "Marta#2", "Luca"], found: true),
        Change(["Marta", "Luca"], 0, ["Banca", "Marta", "Luca"], found: true), Change(["Marta", "Luca"], 1, ["Banca", "Marta", "Luca"], found: true),
        Change(["Marta", "Luca"], 0, ["Marta", "Banca", "Luca"], found: true), Change(["Banca", "Marta", "Luca"], 1, ["Marta", "Luca"], found: true),
        Change(["Banca", "Marta", "Luca"], 0, ["Marta", "Luca"], found: false), Change(["Marta", "Luca"], 0, ["Banca", "Luca"], found: false),
        Change(["Marta", "Luca", "Anna"], 0, ["Marta", "Luca"], found: true), Change(["Marta", "Luca", "Anna"], 0, ["Anna", "Luca", "Marta"], found: true),
        Change(["Marta", "Luca"], 0, ["Luca", "Marta"], found: true), Change(["Marta"], 0, ["Banca", "Marta"], found: true),
        Change(["Marta", "Marta#2", "Luca"], 0, ["Marta#3", "Marta", "Marta#2", "Luca"], found: false), Change(["Marta", "Marta#2", "Luca"], 1, ["Marta#2", "Luca"], found: false),
        Change(["Marta", "Marta#2", "Luca"], 0, ["Marta#2", "Luca"], found: false), Change(["Marta", "Marta#2", "Luca"], 0, ["Luca", "Marta", "Marta#2"], found: false),
        Change(["Marta", "Marta#2", "Luca"], 0, ["Marta#3", "Marta", "Marta#2"], found: false), Change(["Marta", "Luca"], 0, ["Marta#2", "Marta", "Luca"], found: false),
        Change(["Marta"], 0, ["Banca"], found: false), Change(["Marta/Fattura"], 0, ["Marta/Cena"], found: false), Change(["Marta"], 0, ["Marta"], found: true),
        Change(["Marta", "Marta#2"], 0, ["Marta#3", "Marta", "Marta#2"], found: false),
        Change(["Marta/Fattura", "Marta/Cena"], 0, ["Marta/Saluti", "Marta/Fattura", "Marta/Cena"], found: true),
        Change(["Marta/Fattura", "Luca/Cena"], 0, ["Marta/Saluti", "Luca/Cena"], found: false),
    ]

    @Test("A row comes in on top, goes, the list is sorted again, two rows of one sender: its own row or none, and it is noticed", arguments: changes, Around.allCases)
    func rows(_ change: Change, _ around: Around) throws {
        let (drawn, fresh) = (mailTable(around.elements + mails(change.before)), mailTable(around.elements + mails(change.after)))
        let items = NumberedControls.choose(from: drawn)
        for button in [2, 3] {
            let item = try #require(items.first { $0.element.id == change.row * 4 + 1 + button })
            let found = NumberedControls.find(item, drawnFrom: drawn, in: fresh)
            let row = found.map { change.after[($0.id - 1) / 4] }
            #expect(row == nil || (row == change.before[change.row] && found?.label == item.element.label))
            if around == .nothing { #expect((found != nil) == change.isFound) }
        }
        #expect(NumberedControls.hasChanged(items, drawnFrom: drawn, to: fresh) == (change.before != change.after))
    }

    @Test("A list of forty: one row more or less at the end is noticed")
    func long() {
        let names = (0..<20).map { "Persona \($0)" }
        let drawn = mailTable(mails(names)), items = NumberedControls.choose(from: drawn)
        #expect(!NumberedControls.hasChanged(items, drawnFrom: drawn, to: drawn))
        #expect(NumberedControls.hasChanged(items, drawnFrom: drawn, to: mailTable(mails(names.dropLast()))))
        #expect(NumberedControls.hasChanged(items, drawnFrom: drawn, to: mailTable(mails(names + ["Banca"]))))
    }

    @Test("What changes by itself in a row (how much is done, a clock) is not another row")
    func progress() throws {
        let drawn = mailTable(mails(["video.mp4/34 %", "foto.zip/1:23", "film.mov/3 MB di 10"])), fresh = mailTable(mails(["video.mp4/35 %", "foto.zip/1:24", "film.mov/4 MB di 10"]))
        let items = NumberedControls.choose(from: drawn)
        #expect(items.compactMap { NumberedControls.find($0, drawnFrom: drawn, in: fresh)?.id } == items.map(\.element.id))
        #expect(!NumberedControls.hasChanged(items, drawnFrom: drawn, to: fresh))
    }

    /// One is dealt with and goes, the next comes in its place: they differ by a number, which is no count.
    static let otherNumbers: [([String], [String])] = [
        (["Marta/Ordine 4512", "Luca/Cena"], ["Marta/Ordine 4513", "Luca/Cena"]), (["Marta/Ordine n. 4512", "Luca/Cena"], ["Marta/Ordine n. 4513", "Luca/Cena"]),
        (["Amazon/Il tuo ordine 11 è partito", "Luca/Cena", "Anna/Saluti"], ["Amazon/Il tuo ordine 12 è partito", "Luca/Cena", "Anna/Saluti"]),
        (["Marta/Fattura 12", "Luca/Cena"], ["Luca/Cena", "Marta/Fattura 13"]), (["4512 · Marta/Pacco", "4400 · Luca/Pacco"], ["4513 · Marta/Pacco", "4400 · Luca/Pacco"]),
        (["Bonifico 100/Rossi", "Bonifico 200/Bianchi"], ["Bonifico 900/Rossi", "Bonifico 200/Bianchi"]), (["Rossi/Bonifico 100 €", "Bianchi/Bonifico 200 €"], ["Rossi/Bonifico 900 €", "Bianchi/Bonifico 200 €"]),
        (["Rossi/€ 100", "Bianchi/€ 200"], ["Rossi/€ 900", "Bianchi/€ 200"]), (["Roma/Volo 9:40", "Parigi/Volo 9:55"], ["Roma/Volo 11:15", "Parigi/Volo 9:55"]),
        (["Roma/9:40", "Parigi/9:55"], ["Roma/11:15", "Parigi/9:55"]), (["Yoga/Corso 30 min", "Pilates/Corso 60 min"], ["Yoga/Corso 45 min", "Pilates/Corso 60 min"]),
        (["Marta/Piano 10 GB", "Luca/Piano 20 GB"], ["Marta/Piano 50 GB", "Luca/Piano 20 GB"]), (["Marta/7 min fa", "Luca/Ieri"], ["Marta/1 min fa", "Luca/Ieri"]),
    ]

    @Test("An order, a price, a flight in the place of another that differs by a number: not the same row, and it is noticed", arguments: otherNumbers)
    func anotherNumber(_ before: [String], _ after: [String]) throws {
        let (drawn, fresh) = (mailTable(mails(before, archive: "Prenota")), mailTable(mails(after, archive: "Prenota"))), items = NumberedControls.choose(from: drawn)
        let item = try #require(items.first { $0.element.id == 3 })
        #expect(NumberedControls.find(item, drawnFrom: drawn, in: fresh) == nil)
        #expect(NumberedControls.hasChanged(items, drawnFrom: drawn, to: fresh))
        #expect(TargetResolver.resolve(.press(3), in: fresh, modelSnapshot: drawn) == .stale(3))
        #expect(TargetResolver.revalidate(.press(3), approved: drawn.element(3), approvedIn: drawn, in: fresh) == nil)
    }

    @Test("Products side by side, the name above: another comes first, and it is the same product or none")
    func cards() {
        func shop(_ names: [String]) -> UISnapshot {
            mailTable([element(900, "AXStaticText", "Offerte", x: 0, y: 0, width: 100, height: 20)] + names.enumerated().flatMap { index, name -> [UIElement] in
                let (x, y) = (Double(index % 3 * 200), Double(30 + index / 3 * 200))
                return [element(index * 2 + 1, "AXStaticText", name, x: x, y: y, width: 150, height: 20), element(index * 2 + 2, "AXButton", "Aggiungi", x: x, y: y + 30, width: 90, height: 24)]
            })
        }
        let before = ["Scarpe", "Borsa", "Cappello", "Sciarpa", "Guanti"], after = ["Ombrello"] + before.dropLast()
        let (drawn, fresh) = (shop(before), shop(after)), items = NumberedControls.choose(from: drawn)
        let found = items.map { NumberedControls.find($0, drawnFrom: drawn, in: fresh).map { after[$0.id / 2 - 1] } }
        #expect(found == ["Scarpe", "Borsa", "Cappello", "Sciarpa", nil])
        #expect(NumberedControls.hasChanged(items, drawnFrom: drawn, to: fresh))
    }

    @Test("In a bar with nothing but buttons one has another name now («Riproduci», «Pausa»): the others are the same, those whose name is elsewhere too")
    func renamedInABar() {
        func player(_ play: String) -> UISnapshot {
            mailTable([play, "Avanti", "", "Altro"].enumerated().map { element($0 + 1, "AXButton", $1, x: Double($0 * 50), y: 0, width: 40, height: 24) }
                + [element(5, "AXTextField", "Cerca", x: 300, y: 0, width: 100, height: 24), element(6, "AXButton", "", x: 0, y: 200, width: 24, height: 24), element(7, "AXButton", "Altro", x: 90, y: 200, width: 24, height: 24)])
        }
        let (drawn, fresh) = (player("Riproduci"), player("Pausa")), items = NumberedControls.choose(from: drawn)
        #expect(items.map { NumberedControls.find($0, drawnFrom: drawn, in: fresh)?.id } == [nil, 2, 3, 4, 5, 6, 7])
        #expect(!NumberedControls.hasChanged(items, drawnFrom: drawn, to: fresh))
        for id in 2...7 { #expect(TargetResolver.resolve(.press(id), in: fresh, modelSnapshot: drawn) == .target(fresh.element(id)!)) }
    }

    @Test("Icons with no name side by side: a clock beside them is nothing, one more in front of them is")
    func icons() {
        func player(_ count: Int, _ time: String) -> UISnapshot {
            mailTable((0..<count).map { element($0 + 1, "AXButton", "", x: Double($0 * 40), y: 0, width: 24, height: 24) } + [element(50, "AXStaticText", time, x: Double(count * 40), y: 0, width: 60, height: 20)])
        }
        let drawn = player(3, "1:23"), items = NumberedControls.choose(from: drawn)
        #expect(items.prefix(2).allSatisfy { NumberedControls.find($0, drawnFrom: drawn, in: player(3, "1:24"))?.id == $0.element.id })
        #expect(items.allSatisfy { NumberedControls.find($0, drawnFrom: drawn, in: player(4, "1:23")) == nil })
    }
}

/// The whole way: what was said, what was pressed, what was drawn and told.
@Suite("Numbers: the press in a list that changes")
struct NumbersInListsTests {
    private static let gone = "Quello che hai scelto non c'è più: ecco i numeri nuovi."

    @Test("A mail comes in on top between the number and the press: the one read is pressed where it is now", arguments: [
        ("uno", Action.press(7)), ("doppio clic sull'uno", .pointerClick(x: 412, y: 52, button: .left, count: 2, modifiers: [])),
    ])
    func moved(_ said: String, _ action: Action) async throws {
        let rig = try NumbersRig(NumbersScreen(mails(["Marta", "Luca"])))
        await rig.show("mostra i numeri", 4)
        rig.screen.show(mails(["Banca", "Marta", "Luca"]))
        await rig.harness.session.handle(utterance: said)
        #expect(rig.harness.actor.performed == [action])
    }

    @Test("Another mail of the same sender: nothing is pressed, the numbers are drawn again, and it is said", arguments: ["uno", "clic destro sull'uno", "trascina l'uno sul tre"])
    func lost(_ said: String) async throws {
        let rig = try NumbersRig(NumbersScreen(mails(["Marta", "Luca"])))
        await rig.show("mostra i numeri", 4)
        rig.screen.show(mails(["Marta#2", "Marta", "Luca"]))
        await rig.harness.session.handle(utterance: said)
        #expect(rig.harness.actor.performed.isEmpty)
        #expect(await eventually { rig.events.numbersUp == [4, 0, 6] })
        #expect(rig.events.spoken == [Self.gone])
    }

    @Test("It comes in while OnlySky's panel asks: what was approved was of another row, and nothing is pressed", arguments: ["due", "doppio clic sul due"])
    func whileAsking(_ said: String) async throws {
        let screen = NumbersScreen(mails(["Marta", "Luca"], delete: "Elimina account"))
        let rig = try NumbersRig(screen, confirm: true, profile: .strict, holdConfirmation: true)
        await rig.show("mostra i numeri", 4)
        async let turn: Void = rig.harness.session.handle(utterance: said)
        await rig.harness.confirmer.entered.wait()
        screen.show(mails(["Banca", "Marta", "Luca"], delete: "Elimina account"))
        rig.harness.confirmer.release?.signal()
        await turn
        #expect(rig.harness.confirmer.asked.count == 1 && rig.harness.actor.performed.isEmpty)
        #expect(await eventually { rig.events.numbersUp == [4, 0, 6] })
    }

    @Test("While they are up a mail comes in: they are drawn again, and a number begun before that is not taken for the new row's")
    func redrawn() async throws {
        let rig = try NumbersRig(NumbersScreen(mails(["Marta", "Luca"])))
        await rig.show("mostra i numeri", 4)
        let before = rig.harness.clock.current
        rig.screen.show(mails(["Banca", "Marta", "Luca"]))
        rig.harness.advance(seconds: 2)
        #expect(await eventually { rig.events.numbersUp.last == 6 })
        guard case .refused = rig.harness.session.pickNumbered("uno", since: before) else {
            Issue.record("«uno» was read off the numbers before")
            return
        }
    }
}
