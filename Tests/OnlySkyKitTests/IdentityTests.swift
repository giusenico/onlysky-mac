// L6: `#N` re-resolved in a fresh table must still be the row the model saw. Role and label alone cannot
// tell apart rows that share them (a reordered list of "Rispondi" buttons): then the frame must match too.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Element identity across tables")
struct IdentityTests {
    /// Three "Rispondi" rows (#3, #4, #5) and a unique "Archivia" (#6).
    static func mailList(replyYs: [Double] = [100, 140, 180], archiveY: Double = 300) -> UISnapshot {
        var elements = [
            element(1, "AXButton", "Nuovo", x: 10, y: 10, width: 80, height: 30),
            element(2, "AXTextField", "Cerca", x: 100, y: 10, width: 200, height: 24),
        ]
        for (index, y) in replyYs.enumerated() {
            elements.append(element(3 + index, "AXButton", "Rispondi", x: 400, y: y, width: 90, height: 28))
        }
        elements.append(element(6, "AXButton", "Archivia", x: 400, y: archiveY, width: 90, height: 28))
        return Sample.snapshot(app: "Mail", bundleID: "com.apple.mail", elements: elements)
    }

    @Test("A duplicated role+label at another place → stale (the list reordered under #N)", arguments: [
        (CGFloat(0), true), (8, true), (9, false), (40, false),
    ])
    func duplicatesNeedTheFrame(shift: CGFloat, same: Bool) {
        let model = Self.mailList()
        let fresh = Self.mailList(replyYs: [100, 140 + Double(shift), 180 + 2 * Double(shift)])
        let expected: TargetResolution = same ? .target(fresh.element(4)) : .stale(4)
        #expect(TargetResolver.resolve(.press(4), in: fresh, modelSnapshot: model) == expected)
    }

    @Test("A unique role+label may move: still the same element")
    func uniqueMayMove() {
        let model = Self.mailList()
        let fresh = Self.mailList(archiveY: 520)
        #expect(TargetResolver.resolve(.press(6), in: fresh, modelSnapshot: model) == .target(fresh.element(6)))
    }

    @Test("Duplicated only in the fresh table (a second row appeared) → the frame decides")
    func duplicateInFreshTableOnly() {
        let model = Sample.snapshot(app: "Mail", bundleID: "com.apple.mail", elements: [
            element(1, "AXButton", "Rispondi", x: 400, y: 100, width: 90, height: 28),
        ])
        let fresh = Sample.snapshot(app: "Mail", bundleID: "com.apple.mail", elements: [
            element(1, "AXButton", "Rispondi", x: 400, y: 160, width: 90, height: 28),
            element(2, "AXButton", "Rispondi", x: 400, y: 100, width: 90, height: 28),
        ])
        #expect(TargetResolver.resolve(.press(1), in: fresh, modelSnapshot: model) == .stale(1))
    }

    @Test("After a confirmation: a duplicated row that moved is no longer the approved one")
    func revalidateDuplicates() {
        let approvedIn = Self.mailList()
        let approved = approvedIn.element(4)
        let moved = Self.mailList(replyYs: [100, 180, 140])
        let settled = Self.mailList(replyYs: [100, 144, 180])
        #expect(TargetResolver.revalidate(.press(4), approved: approved, approvedIn: approvedIn, in: moved) == nil)
        #expect(TargetResolver.revalidate(.press(4), approved: approved, approvedIn: approvedIn, in: settled) == .some(settled.element(4)))
        let archive = approvedIn.element(6)
        #expect(TargetResolver.revalidate(.press(6), approved: archive, approvedIn: approvedIn, in: Self.mailList(archiveY: 500)) != nil)
    }

    @Test("End to end: the executor's #4 after the list reordered → stale, nothing pressed on the wrong row")
    func reorderedListEndToEnd() async {
        let model = Self.mailList()
        let reordered = Self.mailList(replyYs: [100, 220, 140])
        // The scroll changes the screen, so `press #4` is resolved against the fresh (reordered) table.
        let reader = FakeReader(sequence: [model, reordered])
        let executor = FakeExecutor([[.text("scroll down 1"), .text("press #4")], [.text("done")]])
        let harness = Harness(mode: .act, reader: reader, executor: executor)
        await harness.run(Sample.modelUtterance)

        #expect(harness.actor.performed == [.scroll(.down, amount: 1)])
        #expect(harness.events.skips.contains(Messages.changedElement(4)))
    }
}
