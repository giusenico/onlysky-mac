// The look of OnlySky's bar: where it goes and how large its words are.
import AppKit
import Foundation
import OnlySkyCore
import OnlySkyKit
import SwiftUI
import Testing
@testable import OnlySkyAppCore

private let visible = CGRect(x: 0, y: 70, width: 1440, height: 805)
private let height: CGFloat = 900
private let reply = CGSize(width: 520, height: 96)

private func place(
    _ work: BarWork = BarWork(), look: BarLook, keepOut: [CGRect] = [], boards: [CGRect] = [], current: BarSlot? = nil
) -> BarSlot? {
    BarGeometry.placement(
        size: reply, visibleFrame: visible, work: work, keepOut: keepOut, boards: boards, current: current, look: look, mainScreenHeight: height
    )?.slot
}

private func area(of slot: BarSlot) -> CGRect {
    let placement = BarGeometry.placement(
        size: reply, visibleFrame: visible, work: BarWork(), keepOut: [], current: nil, look: BarLook(place: slot), mainScreenHeight: height
    )!
    return ScreenGeometry.topLeftRect(fromAppKit: placement.frame, mainScreenHeight: height)
}

@Suite("The reply goes where the owner prefers it")
struct BarPreferredPlaceTests {
    @Test("There, whatever texts are under it, and whatever place it was in", arguments: BarSlot.allCases)
    func chosen(_ slot: BarSlot) {
        let page = BarWork(items: (0..<40).map { CGRect(x: 20, y: 30 + 20 * CGFloat($0), width: 1400, height: 18) })
        #expect(place(look: BarLook(place: slot)) == slot)
        #expect(place(page, look: BarLook(place: slot), current: .bottomCentre) == slot)
    }

    @Test("Never on the field being written in, on what was just acted on, on a target, nor on the board: as near as can be, then back")
    func inTheWay() {
        let look = BarLook(place: .topTrailing)
        let under = area(of: .topTrailing).insetBy(dx: 150, dy: 30)
        #expect(place(BarWork(focus: under), look: look, current: .topTrailing) == .topCentre)
        #expect(place(BarWork(recent: under), look: look, current: .topTrailing) == .topCentre)
        #expect(place(look: look, keepOut: [under], current: .topTrailing) == .topCentre)
        #expect(place(look: look, boards: [under], current: .topTrailing) == .topCentre)
        #expect(place(look: look, current: .topCentre) == .topTrailing)
    }

    @Test("Guida's mark: the place chosen when it is clear, else by the usual rule")
    func mark() {
        func slot(_ look: BarLook, _ point: CGPoint) -> BarSlot? {
            BarGeometry.placement(
                size: reply, visibleFrame: visible, avoid: [CGRect(x: point.x - 22, y: point.y - 22, width: 44, height: 44)], look: look, mainScreenHeight: height
            )?.slot
        }
        #expect(slot(BarLook(place: .topLeading), CGPoint(x: 700, y: 400)) == .topLeading)
        #expect(slot(BarLook(place: .topLeading), CGPoint(x: 100, y: 80)) == .bottomCentre)
        #expect(slot(BarLook(), CGPoint(x: 700, y: 400)) == .bottomCentre)
    }

    @Test("While Guida's mark is up it keeps off OnlySky's own windows too, unless there is no other place")
    func markAndCard() {
        let mark = CGRect(x: 678, y: 378, width: 44, height: 44)
        func slot(_ boards: [CGRect]) -> BarSlot? {
            BarGeometry.placement(
                size: reply, visibleFrame: visible, avoid: [mark], boards: boards, look: BarLook(place: .topTrailing), mainScreenHeight: height
            )?.slot
        }
        #expect(slot([]) == .topTrailing)
        #expect(slot([area(of: .topTrailing).insetBy(dx: 120, dy: 10)]) == .bottomCentre)
        #expect(slot([CGRect(x: 0, y: 0, width: 1440, height: 900)]) == .topTrailing)
    }

    @Test("«Spostati»: anywhere but there, for now; over what must be clear, never")
    func aside() {
        #expect(place(look: BarLook(avoided: .bottomCentre), current: .bottomCentre) == .bottomTrailing)
        #expect(place(look: BarLook(place: .topTrailing, avoided: .topTrailing), current: .topTrailing) == .topCentre)
        // Something on every other place, at its outer end: these six overlap.
        let all = BarSlot.allCases.filter { $0 != .bottomCentre }.map { slot in
            let frame = area(of: slot)
            return slot.side == .centre ? frame : CGRect(x: slot.side == .left ? frame.minX : frame.maxX - 100, y: frame.minY, width: 100, height: 60)
        }
        #expect(place(look: BarLook(avoided: .bottomCentre), keepOut: all) == .bottomCentre)
    }
}

@Suite("The reply's place and size, asked for")
@MainActor
struct BarLookTests {
    @Test("What is not said stays as it is", arguments: [
        (BarCommand.move(row: .top, side: .right), BarSlot.bottomCentre, BarSlot.topTrailing), (.move(row: .top, side: nil), .bottomTrailing, .topTrailing),
        (.move(row: nil, side: .left), .topCentre, .topLeading), (.move(row: .bottom, side: nil), .topCentre, .bottomCentre),
        (.move(row: nil, side: .centre), .bottomLeading, .bottomCentre), (.stay, .topLeading, .topLeading),
    ] as [(BarCommand, BarSlot, BarSlot)])
    func moves(_ command: BarCommand, _ current: BarSlot, _ expected: BarSlot) {
        let (look, said) = BarLook().applying([command], current: current)
        #expect(look == BarLook(place: expected))
        #expect(!said.isEmpty)
    }

    @Test("The place chosen counts before the one it is in for a moment")
    func fromTheChosen() {
        #expect(BarLook(place: .topTrailing).applying([.move(row: .bottom, side: nil)], current: .topCentre).look.place == .bottomTrailing)
    }

    @Test("Out of the way, then back by itself")
    func asideAndBack() {
        let aside = BarLook(place: .topLeading).applying([.aside], current: .topLeading).look
        #expect(aside == BarLook(place: .topLeading, avoided: .topLeading))
        #expect(aside.applying([.automatic], current: .topCentre).look == BarLook())
        #expect(aside.applying([.move(row: .top, side: .left)], current: .topCentre).look == BarLook(place: .topLeading))
        // «Torna al tuo posto»: the one the owner chose, if it had been sent away from there.
        let (back, said) = aside.applying([.back], current: .topCentre)
        #expect(back == BarLook(place: .topLeading) && said.contains(BarSlot.topLeading.words))
        #expect(BarLook(avoided: .bottomCentre).applying([.back], current: .topCentre).look == BarLook())
        #expect(BarLook(place: .topLeading).applying([.back], current: .topLeading).look == BarLook())
    }

    @Test("Bigger and smaller, one step at a time, to the ends; both in one sentence")
    func sizes() {
        var look = BarLook()
        look = look.applying([.bigger], current: nil).look
        #expect(look.size == .large)
        look = look.applying([.bigger], current: nil).look
        #expect(look.size == .largest)
        look = look.applying([.bigger], current: nil).look
        #expect(look.size == .huge && look.size.scale == 2)
        let (same, said) = look.applying([.bigger], current: nil)
        #expect(same == look && said.contains("massima"))
        #expect(look.applying([.smaller], current: nil).look.size == .largest)
        #expect(look.applying([.standardSize], current: nil).look.size == .standard)
        #expect(BarLook().applying([.move(row: .top, side: .right), .bigger], current: nil).look == BarLook(place: .topTrailing, size: .large))
    }

    @Test("Remembered; out of the way is not; junk in the file is nothing")
    func kept() {
        let store = InMemoryPreferences()
        let settings = SettingsModel(store: store)
        #expect(settings.barLook == BarLook())
        var rebuilt = 0
        let watch = settings.changes.sink { rebuilt += 1 }
        _ = settings.applyToBar([.move(row: .top, side: .right), .bigger], current: nil)
        _ = settings.applyToBar([.aside], current: .topTrailing)
        #expect(settings.barLook == BarLook(place: .topTrailing, avoided: .topTrailing, size: .large))
        #expect(SettingsModel(store: store).barLook == BarLook(place: .topTrailing, size: .large))
        settings.setBarPlace(nil)
        settings.setBarTextSize(.standard)
        #expect(SettingsModel(store: store).barLook == BarLook())
        // The session goes on: nothing of it depends on this.
        #expect(rebuilt == 0)
        watch.cancel()
        store.set("nowhere", forKey: PreferenceKey.barPlace)
        store.set(7, forKey: PreferenceKey.barTextSize)
        #expect(SettingsModel(store: store).barLook == BarLook())
    }

    @Test("The bar on screen changes at once")
    func atOnce() {
        let bar = BarModel(scheduler: ManualScheduler())
        bar.continuousListening = true
        bar.look = BarLook(place: .topTrailing, size: .largest)
        #expect(bar.display?.look == BarLook(place: .topTrailing, size: .largest))
    }

    @Test("Bigger letters: a wider bar, the same words on a line, all of them read", arguments: BarTextSize.allCases)
    func letters(_ size: BarTextSize) {
        let text = String(repeating: "Ho aperto le tue note e ho scritto quello che mi hai chiesto. ", count: 4)
        let content = BarContent(mark: .reply, text: text)
        let (width, standard) = (BarLayout.width(for: content, size: size), BarLayout.width(for: content))
        #expect(size == .standard ? width == standard : (width > standard) == (size.scale > 1))
        let lines = BarLayout.lines(of: text, font: BarType(size).reply, width: BarLayout.textWidth(inBar: width, size: size))
        let usual = BarLayout.lines(of: text, font: BarType(.standard).reply, width: BarLayout.textWidth(inBar: standard))
        #expect(abs(lines - usual) <= 1)
    }

    @Test("The orb and the pill grow with the words, up to twice; with small words they stay as they are", arguments: BarTextSize.allCases)
    func orbAndPill(_ size: BarTextSize) {
        func height(_ content: BarContent, _ size: BarTextSize) -> CGFloat { NSHostingView(rootView: BarView(content: content, size: size)).fittingSize.height }
        for content in [BarContent.working(listening: true), .paused, BarContent(mark: .thinking, text: "Ci penso…", emphasis: .quiet)] {
            #expect(abs(height(content, size) - height(content, .standard) * max(1, size.scale)) <= 2, "\(size)")
        }
    }

    @Test("At every size the bar stays on its screen, however small and whatever it says", arguments: BarTextSize.allCases)
    func onScreen(_ size: BarTextSize) {
        let long = String(repeating: "Ho aperto le tue note e ho scritto quello che mi hai chiesto. ", count: 30)
        // The most there can be: a cut reply under everything a turn leaves, or a task's strip, with cut replies beside the task.
        let stacks = [
            BarContent(mark: .reply, utterance: "«\(long)»", actionLine: long, text: long, detail: long, note: long, asides: [BarAsideLine(text: long)]),
            BarContent(mark: .thinking, utterance: "«\(long)»", actionLine: long, text: "Ci penso…", emphasis: .quiet, note: long, asides: [BarAsideLine(text: long), BarAsideLine(text: long)]),
        ]
        let contents = stacks + [BarContent(mark: .reply, utterance: "«riassumi»", text: long), .working(listening: true), BarContent(mark: .reply, text: "Fatto.")]
        for visible in [CGRect(x: 0, y: 0, width: 1024, height: 620), CGRect(x: -1920, y: 40, width: 1470, height: 860), CGRect(x: 0, y: 0, width: 2560, height: 1390)] {
            let room = BarGeometry.room(in: visible)
            for content in contents {
                let (fitted, bar) = BarGeometry.fitting(size, in: room) {
                    NSHostingView(rootView: BarView(content: content, size: $0, maxWidth: room.width)).fittingSize
                }
                #expect(fitted == size || stacks.contains(content), "only what is higher than the screen is written smaller")
                for slot in BarSlot.allCases {
                    let place = BarGeometry.placement(
                        size: bar, visibleFrame: visible, work: BarWork(), keepOut: [], current: nil, look: BarLook(place: slot), mainScreenHeight: visible.maxY
                    )
                    #expect(place.map { visible.contains($0.frame) } == true, "\(size) \(visible.size) \(slot) \(bar)")
                }
            }
        }
    }
}
