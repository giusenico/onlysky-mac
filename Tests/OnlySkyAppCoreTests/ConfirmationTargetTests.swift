// Where an action will land, shown before the user approves it: the request's `targetFrame` drawn as a
// dashed "awaiting confirmation" ring while the panel is up (gone on every outcome), the panel on the
// screen that holds the frame and never on top of it when there is room, «Posizione non disponibile» when
// there is no frame.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

private let framedRequest = ConfirmationRequest(
    action: .press(3), targetLabel: "Invia", appName: "Mail", reason: "l'etichetta contiene «invia»", targetFrame: Sample.frame
)

@Suite("Confirmation target: prompt")
struct ConfirmationPromptTests {
    @Test("The prompt carries the request's frame; none or a degenerate one → nil")
    func frame() {
        #expect(ApprovalPrompt(id: 1, request: framedRequest, deadline: Date()).targetFrame == Sample.frame)
        #expect(ApprovalPrompt(id: 2, request: Sample.request, deadline: Date()).targetFrame == nil)
        let degenerate = [CGRect.zero, CGRect(x: CGFloat.nan, y: 0, width: 10, height: 10), CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 4)]
        for rect in degenerate {
            let request = ConfirmationRequest(action: .press(1), targetLabel: nil, appName: "Mail", reason: "r", targetFrame: rect)
            #expect(ApprovalPrompt(id: 3, request: request, deadline: Date()).targetFrame == nil)
        }
    }

    @Test("Location line: the highlight when one is drawn, «Posizione non disponibile» otherwise")
    func locationLine() {
        let framed = ApprovalPrompt(id: 1, request: framedRequest, deadline: Date())
        #expect(framed.locationText(highlighted: true) == ApprovalPrompt.locationShownText)
        #expect(ApprovalPrompt.locationShownText == "Posizione: riquadro tratteggiato sullo schermo")
        // A frame on no screen draws nothing: the panel then says the position is unavailable.
        #expect(framed.locationText(highlighted: false) == "Posizione non disponibile")
        let plain = ApprovalPrompt(id: 2, request: Sample.request, deadline: Date())
        #expect(plain.locationText(highlighted: false) == ApprovalPrompt.locationUnavailableText)
    }
}

/// Records what the ring shows at the moment the panel appears and at the moment it is dismissed.
@MainActor
private final class RingCheckingPresenter: ApprovalPresenting {
    let ring: RingModel
    var atPresent: [RingDisplay?] = []
    var atDismiss: [RingDisplay?] = []

    init(ring: RingModel) {
        self.ring = ring
    }

    func present(_ prompt: ApprovalPrompt) { atPresent.append(ring.display) }
    func dismiss() { atDismiss.append(ring.display) }
}

@Suite("Confirmation target: ring")
@MainActor
struct ConfirmationRingTests {
    private func make() -> (ApprovalModel, RingModel, ManualScheduler, RingCheckingPresenter) {
        let scheduler = ManualScheduler()
        let approval = ApprovalModel(scheduler: scheduler, uptime: { scheduler.uptime })
        let ring = RingModel()
        ring.follow(approval)
        let presenter = RingCheckingPresenter(ring: ring)
        approval.presenter = presenter
        return (approval, ring, scheduler, presenter)
    }

    private func begin(_ approval: ApprovalModel, _ request: ConfirmationRequest = framedRequest) async -> Task<ConfirmationReply, Never> {
        let task = Task { @MainActor in await approval.request(request) }
        _ = await eventually { approval.prompt != nil }
        return task
    }

    private let pending = RingDisplay(frame: Sample.frame, style: .awaitingConfirmation)

    @Test("Its style: dashed amber «in attesa di conferma», 4 pt, 3 pt from the frame (unchanged)")
    func style() {
        #expect(RingDisplay.thickness(.awaitingConfirmation) == 4)
        #expect(RingDisplay.gap == 3)
        #expect(RingDisplay.isDashed(.awaitingConfirmation))
    }

    @Test("Up when the panel appears, with no timeout of its own; gone before the panel is dismissed on approval")
    func approve() async {
        let (approval, ring, scheduler, presenter) = make()
        let task = await begin(approval)
        #expect(presenter.atPresent == [pending])
        #expect(ring.display == pending)
        scheduler.advance(by: 5)
        #expect(ring.display == pending)
        approval.click(at: scheduler.uptime)
        #expect(ring.display == nil)
        #expect(presenter.atDismiss == [nil])
        #expect(await task.value == .approved)
    }

    @Test("Gone on every other outcome: Esc, timeout, the session replaced, the turn cancelled")
    func everyOutcome() async {
        let (approval, ring, scheduler, presenter) = make()

        var task = await begin(approval)
        _ = approval.handleKey(.escape)
        #expect(ring.display == nil)
        #expect(await task.value == .denied)

        task = await begin(approval)
        #expect(ring.display == pending)
        scheduler.advance(by: ApprovalModel.timeout)
        #expect(ring.display == nil)
        #expect(await task.value == .unanswered)

        task = await begin(approval)
        approval.denyPending()
        #expect(ring.display == nil)
        #expect(await task.value == .denied)

        task = await begin(approval)
        task.cancel()
        #expect(await eventually { ring.display == nil })
        #expect(await task.value == .denied)
        #expect(presenter.atDismiss == [nil, nil, nil, nil])
    }

    @Test("A request without a frame right after one with a frame: no stale ring, «Posizione non disponibile»")
    func nilFrameAfterFrame() async {
        let (approval, ring, _, presenter) = make()
        var task = await begin(approval)
        #expect(ring.display == pending)
        _ = approval.handleKey(.escape)
        _ = await task.value
        let chord = ConfirmationRequest(action: .key(KeyChord(modifiers: [.cmd], key: "q")), targetLabel: nil, appName: "Terminale", reason: "app sensibile")
        task = await begin(approval, chord)
        #expect(ring.display == nil)
        #expect(presenter.atPresent == [pending, nil])
        #expect(approval.prompt?.targetFrame == nil)
        #expect(approval.prompt?.locationText(highlighted: false) == "Posizione non disponibile")
        approval.denyPending()
        _ = await task.value
    }

    @Test("No frame → nothing drawn while the panel is up")
    func noFrame() async {
        let (approval, ring, _, presenter) = make()
        let task = await begin(approval, Sample.request)
        #expect(presenter.atPresent == [nil])
        #expect(ring.display == nil)
        approval.denyPending()
        _ = await task.value
    }

    @Test("Only the prompt moves it; reset clears it; an unusable frame shows nothing")
    func promptOnly() {
        let ring = RingModel()
        ring.showConfirmationTarget(Sample.frame)
        #expect(ring.display == pending)
        ring.showConfirmationTarget(nil)
        #expect(ring.display == nil)
        ring.showConfirmationTarget(Sample.frame)
        ring.reset()
        #expect(ring.display == nil)
        ring.showConfirmationTarget(CGRect(x: CGFloat.nan, y: 0, width: 4, height: 4))
        #expect(ring.display == nil)
    }

    @Test("A session rebuild while the panel is up removes the ring with the panel")
    func rebuildRemoves() async {
        let scheduler = ManualScheduler()
        let approval = ApprovalModel(scheduler: scheduler, uptime: { scheduler.uptime })
        let ring = RingModel()
        ring.follow(approval)
        let presenter = RingCheckingPresenter(ring: ring)
        approval.presenter = presenter
        let harness = CoordinatorHarness(scheduler: scheduler, approval: approval)
        harness.coordinator.launch()
        harness.sessions[0].turn = { _ = await approval.request(framedRequest) }
        harness.coordinator.submit(typed: "premi Invia")
        #expect(await eventually { ring.display == RingDisplay(frame: Sample.frame, style: .awaitingConfirmation) })
        harness.coordinator.rebuild()
        #expect(ring.display == nil)
        #expect(presenter.atDismiss == [nil])
        #expect(!approval.isPending)
    }
}

@Suite("Confirmation target: geometry")
struct ConfirmationGeometryTests {
    /// Main display 1440×900 at the origin; a second one, 1920×1080, to its right (AppKit frames).
    private let main = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let right = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
    private var screens: [CGRect] { [main, right] }
    private let outset = ConfirmationGeometry.ringOutset

    @Test("Frame → the screen that holds most of it; nil frame or a frame on no screen → none")
    func screenChoice() {
        // Top-left contract frames (y down from the main display's top).
        #expect(ConfirmationGeometry.screenIndex(forTopLeft: CGRect(x: 100, y: 100, width: 80, height: 24), mainScreenHeight: 900, screens: screens) == 0)
        #expect(ConfirmationGeometry.screenIndex(forTopLeft: CGRect(x: 2000, y: 500, width: 80, height: 24), mainScreenHeight: 900, screens: screens) == 1)
        // Straddling the edge, mostly on the right-hand screen.
        #expect(ConfirmationGeometry.screenIndex(forTopLeft: CGRect(x: 1420, y: 300, width: 100, height: 30), mainScreenHeight: 900, screens: screens) == 1)
        // The second screen is taller: a point above the main one's top is still on it.
        #expect(ConfirmationGeometry.screenIndex(forTopLeft: CGRect(x: 2000, y: -150, width: 44, height: 44), mainScreenHeight: 900, screens: screens) == 1)
        #expect(ConfirmationGeometry.screenIndex(forTopLeft: nil, mainScreenHeight: 900, screens: screens) == nil)
        #expect(ConfirmationGeometry.screenIndex(forTopLeft: CGRect(x: -500, y: 100, width: 80, height: 24), mainScreenHeight: 900, screens: screens) == nil)
        #expect(ConfirmationGeometry.screenIndex(forTopLeft: .zero, mainScreenHeight: 900, screens: screens) == nil)
    }

    @Test("Highlight: the frame converted to AppKit points, unchanged when it is well inside its screen")
    func highlightInside() throws {
        let frame = CGRect(x: 100, y: 200, width: 80, height: 24)
        let highlight = try #require(ConfirmationGeometry.highlight(forTopLeft: frame, mainScreenHeight: 900, screens: screens, outset: outset))
        #expect(highlight == CGRect(x: 100, y: 900 - 224, width: 80, height: 24))
        #expect(ConfirmationGeometry.highlight(forTopLeft: nil, mainScreenHeight: 900, screens: screens, outset: outset) == nil)
        #expect(ConfirmationGeometry.highlight(forTopLeft: CGRect(x: 5000, y: 100, width: 80, height: 24), mainScreenHeight: 900, screens: screens, outset: outset) == nil)
    }

    @Test("A frame partly off-screen is clamped to its screen, leaving room for the whole ring on that screen")
    func highlightClamps() throws {
        // Hangs off the left edge of the main display and off its top.
        let frame = CGRect(x: -40, y: -10, width: 120, height: 50)
        let highlight = try #require(ConfirmationGeometry.highlight(forTopLeft: frame, mainScreenHeight: 900, screens: screens, outset: outset))
        let inner = main.insetBy(dx: outset, dy: outset)
        #expect(inner.contains(highlight))
        #expect(highlight.minX == inner.minX)
        #expect(highlight.maxY == inner.maxY)
        #expect(highlight.maxX == 80)                  // the visible part keeps its own edges
        #expect(highlight.minY == 860)                 // 900 − (−10 + 50)
        // Every strip of the ring around it lies on the screen.
        for strip in OverlayGeometry.ringStrips(around: highlight, thickness: RingDisplay.thickness(.awaitingConfirmation), gap: RingDisplay.gap) {
            #expect(main.contains(strip))
        }
        // Only a sliver inside the ring's margin: the on-screen part is still shown.
        let sliver = CGRect(x: 1437, y: 400, width: 10, height: 10)   // 3 pt on the main display, the rest on the right one
        let shown = try #require(ConfirmationGeometry.highlight(forTopLeft: sliver, mainScreenHeight: 900, screens: [main], outset: outset))
        #expect(main.contains(shown))
    }

    private let panel = CGSize(width: 460, height: 300)
    private var visible: CGRect { CGRect(x: 0, y: 0, width: 1440, height: 875) }

    private func panelRect(avoiding target: CGRect?) -> CGRect {
        CGRect(origin: ConfirmationGeometry.panelOrigin(panelSize: panel, visibleFrame: visible, avoiding: target, margin: 16), size: panel)
    }

    private func overlapArea(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let i = a.intersection(b)
        return i.isNull ? 0 : i.width * i.height
    }

    @Test("Panel: the usual spot (centred, 62% up) with no frame or a frame far from it")
    func panelUsualSpot() {
        let usual = CGRect(x: 720 - 230, y: 875 * 0.62 - 150, width: 460, height: 300)
        #expect(panelRect(avoiding: nil) == usual)
        #expect(panelRect(avoiding: CGRect(x: 20, y: 20, width: 80, height: 24)) == usual)
    }

    @Test("Panel: moved off a frame under the usual spot, to the nearest free side, inside the visible frame")
    func panelAvoidsFrame() {
        for target in [
            CGRect(x: 700, y: 540, width: 80, height: 24),     // under the panel's middle
            CGRect(x: 480, y: 380, width: 500, height: 40),    // a wide bar under it
            CGRect(x: 600, y: 400, width: 44, height: 44),     // a point's square under its lower half
        ] {
            let rect = panelRect(avoiding: target)
            #expect(overlapArea(rect, target.insetBy(dx: -16, dy: -16)) == 0, "covers \(target)")
            #expect(visible.contains(rect), "outside the screen for \(target)")
        }
    }

    @Test("Panel: when no spot is free it covers as little of the frame as it can, and stays on screen")
    func panelNoRoom() {
        let huge = CGRect(x: 10, y: 10, width: 1420, height: 855)
        let rect = panelRect(avoiding: huge)
        #expect(visible.contains(rect))
        let usual = panelRect(avoiding: nil)
        #expect(overlapArea(rect, huge) <= overlapArea(usual, huge))
        // A large frame with no free side: the spot that covers the least of it (here beside it, not the usual spot).
        let large = CGRect(x: 300, y: 150, width: 840, height: 600)
        let keepOut = large.insetBy(dx: -16, dy: -16)
        let beside = panelRect(avoiding: large)
        #expect(visible.contains(beside))
        #expect(overlapArea(beside, keepOut) > 0)
        #expect(overlapArea(beside, keepOut) < overlapArea(usual, keepOut))
        #expect(overlapArea(beside, keepOut) == 52_800)      // 176 × 300: right of it, clamped to the edge
        // A frame hanging off the screen: the panel is clamped inside the visible frame.
        let offscreen = CGRect(x: 800, y: 600, width: 900, height: 400)
        #expect(visible.contains(panelRect(avoiding: offscreen)))
    }
}
