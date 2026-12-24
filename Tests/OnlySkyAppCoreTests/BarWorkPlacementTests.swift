// What OnlySky says must not cover what the owner is working on. The bar goes by itself where it hides least: never on the
// field being written in, nor on what OnlySky has just acted on, when another place is free; and it does not jump about.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

/// A 1440 × 900 main screen (menu bar 25, Dock 70); frames below are top-left points.
private let visible = CGRect(x: 0, y: 70, width: 1440, height: 805)
private let height: CGFloat = 900
private let reply = CGSize(width: 520, height: 96)

private func place(
    _ work: BarWork, keepOut: [CGRect] = [], boards: [CGRect] = [], current: BarSlot? = nil, size: CGSize = reply
) -> BarPlacement? {
    BarGeometry.placement(size: size, visibleFrame: visible, work: work, keepOut: keepOut, boards: boards, current: current, mainScreenHeight: height)
}

private func topLeft(_ placement: BarPlacement) -> CGRect { ScreenGeometry.topLeftRect(fromAppKit: placement.frame, mainScreenHeight: height) }

/// A chat: the list on the left, the conversation on the right with its messages, the field along the bottom.
private let field = CGRect(x: 420, y: 775, width: 980, height: 40)
private let chat = BarWork(focus: field, items: [CGRect(x: 0, y: 25, width: 1440, height: 805)]
    + (0..<10).map { CGRect(x: 10, y: 90 + 72 * CGFloat($0), width: 380, height: 64) }
    + (0..<9).map { CGRect(x: 440, y: 200 + 62 * CGFloat($0), width: 900, height: 50) })

@Suite("The bar goes off the work by itself")
struct BarWorkPlacementTests {
    @Test("Nothing known of the screen, or nothing under it: its usual place")
    func home() throws {
        let home = BarGeometry.frame(size: reply, visibleFrame: visible)
        #expect(place(BarWork()) == BarPlacement(frame: home, slot: .bottomCentre))
        let window = BarWork(items: [CGRect(x: 100, y: 60, width: 600, height: 400), CGRect(x: 120, y: 80, width: 200, height: 20)])
        #expect(place(window)?.slot == .bottomCentre)
    }

    @Test("Writing in a chat: off the field, off the last messages")
    func chatField() throws {
        let placement = try #require(place(chat))
        #expect(!OverlayGeometry.overlaps(topLeft(placement), field, margin: BarGeometry.keepOutMargin))
        #expect(placement.slot == .topCentre)
    }

    @Test("What OnlySky has just acted on stays in sight")
    func recent() throws {
        let button = CGRect(x: 640, y: 720, width: 160, height: 32)
        #expect(place(BarWork(recent: button))?.slot == .bottomTrailing)
    }

    @Test("A page written in, as big as the screen, cannot be kept clear: the usual place")
    func wholePage() {
        #expect(place(BarWork(focus: CGRect(x: 0, y: 100, width: 1440, height: 730)))?.slot == .bottomCentre)
    }

    @Test("Up already: it stays for a small gain, and moves when the field comes under it")
    func staysPut() {
        #expect(place(BarWork(), current: .topCentre)?.slot == .topCentre)
        let line = CGRect(x: 480, y: 40, width: 120, height: 20)
        #expect(place(BarWork(items: [line]), current: .topCentre)?.slot == .topCentre)
        #expect(place(BarWork(focus: CGRect(x: 480, y: 60, width: 500, height: 40)), current: .topCentre)?.slot == .bottomCentre)
        #expect(place(chat, current: .bottomCentre)?.slot == .topCentre)
    }

    @Test("Never within 12 points of what must be clear (a target, the approval panel); with no such place, off screen")
    func keepOut() throws {
        let home = topLeft(try #require(place(BarWork())))
        let moved = try #require(place(BarWork(), keepOut: [home]))
        #expect(moved.slot != .bottomCentre && !BarGeometry.mustStepAside(moved.frame, keepOut: [home], mainScreenHeight: height))
        #expect(place(BarWork(), keepOut: [CGRect(x: 0, y: 0, width: 1440, height: 900)]) == nil)
        // A small field elsewhere never brings it back on a target.
        #expect(place(chat, keepOut: [topLeft(moved)], current: moved.slot).map { $0.slot != moved.slot } == true)
    }

    @Test("Off the live board when there is another place; over it rather than nowhere")
    func board() {
        #expect(place(BarWork(), boards: [CGRect(x: 380, y: 500, width: 700, height: 330)])?.slot == .topCentre)
        #expect(place(BarWork(), boards: [CGRect(x: 0, y: 25, width: 1440, height: 805)]) != nil)
    }

    @Test("Whatever is on the screen: inside it, off every target, and off the small field when any place is")
    func anyScreen() throws {
        var random = SplitMix(seed: 42)
        for _ in 0..<400 {
            func box(_ w: ClosedRange<CGFloat>, _ h: ClosedRange<CGFloat>) -> CGRect {
                let size = CGSize(width: .random(in: w, using: &random), height: .random(in: h, using: &random))
                return CGRect(origin: CGPoint(x: .random(in: 0...(1440 - size.width), using: &random), y: .random(in: 25...(830 - size.height), using: &random)), size: size)
            }
            let focus = box(80...700, 20...60)
            let work = BarWork(focus: focus, items: (0..<30).map { _ in box(20...600, 14...200) })
            let target = box(20...300, 20...100)
            let size = CGSize(width: .random(in: 300...640, using: &random), height: .random(in: 44...230, using: &random))
            let placement = try #require(place(work, keepOut: [target], size: size))
            #expect(visible.contains(placement.frame))
            #expect(!BarGeometry.mustStepAside(placement.frame, keepOut: [target], mainScreenHeight: height))
            #expect(!OverlayGeometry.overlaps(topLeft(placement), focus, margin: BarGeometry.keepOutMargin))
        }
    }
}

private struct SplitMix: RandomNumberGenerator {
    var seed: UInt64
    mutating func next() -> UInt64 {
        seed &+= 0x9E37_79B9_7F4A_7C15
        var z = seed
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite("What the bar and the approval panel know")
@MainActor
struct WorkOnTheBarTests {
    @Test("The screen as read, and the last thing acted on, reach the window; a new request forgets the latter")
    func model() {
        let bar = BarModel(scheduler: ManualScheduler())
        bar.mode = .act
        bar.continuousListening = true
        let area = WorkArea(focus: field, items: [CGRect(x: 1, y: 2, width: 30, height: 40)])
        bar.setWorkArea(area)
        #expect(bar.display?.work == BarWork(focus: field, items: area.items))
        let target = CGRect(x: 600, y: 300, width: 80, height: 30)
        bar.apply(.willPerform(.press(3), frame: target))
        bar.apply(.performed(.press(3), .ok))
        #expect(bar.work.recent == target && bar.display?.keepOut == [])
        bar.apply(.heard("apri le note"))
        #expect(bar.work == BarWork(focus: field, items: area.items))
    }

    @Test("Said while the panel is up: shown as heard, and it answers nothing; the next panel starts clean")
    func correction() async {
        let model = ApprovalModel(scheduler: ManualScheduler())
        let request = ConfirmationRequest(action: .press(4), targetLabel: "Invia", appName: "Mail", reason: "r", targetRole: "AXButton")
        model.ownerSaid("prima")
        #expect(model.heard == nil)
        let task = Task { @MainActor in await model.request(request) }
        _ = await eventually { model.prompt != nil }
        let deadline = model.deadline
        model.ownerSaid("no, scrivi va bene domani")
        #expect(model.isPending && model.deadline == deadline)
        #expect(model.heard.map(ApprovalModel.heardText) == "Vale solo il tuo clic. Ho sentito: «no, scrivi va bene domani»")
        model.denyPending()
        #expect(await task.value == false && model.heard == nil)
    }
}
