// The real pointer travelling to a target before an action, and what stops it. Fakes only: no event is
// posted and the pointer never moves; time is the fake environment's.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

private let origin = CGPoint(x: 1300, y: 800)
/// The centre of `ActionPerformerTests.send` (#1), and a row-less point elsewhere in the window.
private let sendCentre = CGPoint(x: 140, y: 115)
private let nameCentre = CGPoint(x: 200, y: 212)
private let documentCentre = CGPoint(x: 400, y: 450)

/// To a thousandth of a point: the fake clock counts in seconds, so its steps are off by a hair.
private func rounded(_ point: CGPoint) -> CGPoint {
    CGPoint(x: (point.x * 1000).rounded() / 1000, y: (point.y * 1000).rounded() / 1000)
}

/// Every step of a glide that is never late, rounded.
private func way(from start: CGPoint = origin, to end: CGPoint) -> [CGPoint] {
    PointerPath(from: start, to: end).points.map(rounded)
}

private func moves(from start: CGPoint = origin, to end: CGPoint) -> [TraceEntry] {
    way(from: start, to: end).map(TraceEntry.move)
}

/// An action with a button (or AXPress, or typing) at the end of the way to `target`.
struct ApproachCase: Sendable, CustomStringConvertible {
    let action: Action
    let target: CGPoint
    /// Through `perform(_:snapshot:expectedAtPoint:expectedAtDrop:)`, judged by live hit-test.
    var judged = false

    var description: String { "\(action)\(judged ? " (judged live)" : "")" }

    static let send = ActionPerformerTests.send
    static let clicks: [ApproachCase] = [
        ApproachCase(action: .clickElement(1), target: sendCentre),
        ApproachCase(action: .clickPoint(x: 140, y: 115), target: sendCentre),
        ApproachCase(action: .clickPoint(x: 600, y: 60), target: CGPoint(x: 600, y: 60)),
        ApproachCase(action: .clickPoint(x: 140, y: 115), target: sendCentre, judged: true),
        ApproachCase(action: .pointerClick(x: 140, y: 115, button: .right, count: 1, modifiers: []), target: sendCentre),
        ApproachCase(action: .pointerClick(x: 140, y: 115, button: .left, count: 1, modifiers: [.cmd]), target: sendCentre, judged: true),
    ]
    static let elements: [ApproachCase] = [
        ApproachCase(action: .press(1), target: sendCentre),
        ApproachCase(action: .type(element: 2, text: "ciao"), target: nameCentre),
        ApproachCase(action: .type(element: 4, text: "x"), target: documentCentre),
    ]
    static let drag = ApproachCase(action: .drag(fromX: 140, fromY: 115, toX: 600, toY: 60, modifiers: []), target: sendCentre)
    static let scroll = ApproachCase(action: .scroll(.down, amount: 2), target: CGPoint(x: 400, y: 300))
    static let hover = ApproachCase(action: .movePointer(x: 600, y: 60), target: CGPoint(x: 600, y: 60))
}

@Suite("ActionPerformer pointer glide")
struct PointerGlideTests {
    let env: FakeActorEnvironment

    init() {
        let env = FakeActorEnvironment()
        for element in ActionPerformerTests.snapshot.elements {
            let target = FakeTarget(from: element)
            target.onPress = { [unowned env] in env.note(.press) }
            target.onSetValue = { [unowned env] in env.note(.setValue) }
            env.targets[element.id] = target
        }
        env.cursor = origin
        env.liveHitAt = { _ in .element(ApproachCase.send) }
        self.env = env
    }

    /// The fake's logs, positions rounded as in `way(from:to:)`.
    var trace: [TraceEntry] {
        env.trace.map { if case .move(let point) = $0 { .move(rounded(point)) } else { $0 } }
    }
    var moved: [CGPoint] { env.moves.map(rounded) }

    func perform(_ test: ApproachCase, motion: PointerMotion = .glide) async -> ActionOutcome {
        let performer = ActionPerformer(environment: env, pointerMotion: motion)
        guard test.judged else { return await performer.perform(test.action, snapshot: ActionPerformerTests.snapshot) }
        return await performer.perform(
            test.action, snapshot: ActionPerformerTests.snapshot, expectedAtPoint: ApproachCase.send, expectedAtDrop: nil
        )
    }

    /// In a task of its own, so that a hook can cancel it.
    func performCancellable(_ test: ApproachCase) async -> ActionOutcome {
        await Task { await perform(test) }.value
    }

    var acted: Bool {
        env.trace.contains { entry in
            switch entry {
            case .down, .press, .setValue, .typed, .key, .scroll: return true
            case .check, .move, .pause: return false
            }
        }
    }

    // MARK: Order

    @Test("clicks: hit-test, glide, hover pause, hit-test again, button down with nothing in between", arguments: ApproachCase.clicks)
    func clickOrder(test: ApproachCase) async {
        #expect(await perform(test) == .ok)
        let expected = [.check(test.target)] + moves(to: test.target)
            + [.pause(ActionPerformer.hoverPauseMs), .check(test.target), .down(test.target)]
        #expect(trace == expected)
        #expect(env.moves.count > 15 && env.moves.last == test.target)
    }

    @Test("drag: both ends checked, glide to the start, pause, both checked again, button down there; then its own path")
    func dragOrder() async {
        #expect(await perform(.drag) == .ok)
        let end = CGPoint(x: 600, y: 60)
        let expected = [.check(sendCentre), .check(end)] + moves(to: sendCentre)
            + [.pause(ActionPerformer.hoverPauseMs), .check(sendCentre), .check(end), .down(sendCentre)]
        #expect(Array(trace.prefix(expected.count)) == expected)
        #expect(env.moves.last == sendCentre)
        let dragged = env.pointer.filter { $0.kind == .dragged }.map(\.location)
        #expect(dragged == PointerGestures.dragPath(from: sendCentre, to: end))
        #expect(env.pointer.last?.kind == .up)
    }

    @Test("press #N: the pointer goes to the element, the element is checked again, then AXPress")
    func pressOrder() async {
        #expect(await perform(ApproachCase.elements[0]) == .ok)
        #expect(trace == [.check(sendCentre)] + moves(to: sendCentre) + [.check(sendCentre), .press])
        #expect(env.clicks.isEmpty)
    }

    @Test("press #N without AXPress: a click where the pointer already is")
    func pressFallback() async {
        env.targets[1]!.pressResult = .unsupported
        #expect(await perform(ApproachCase.elements[0]) == .ok)
        #expect(trace == [.check(sendCentre)] + moves(to: sendCentre) + [.check(sendCentre), .press]
            + [.check(sendCentre), .move(sendCentre), .pause(ActionPerformer.hoverPauseMs), .check(sendCentre), .down(sendCentre)])
    }

    @Test("type #N: the pointer goes to the field, the field is checked again, then the text")
    func typeOrder() async {
        #expect(await perform(ApproachCase.elements[1]) == .ok)
        #expect(trace == [.check(nameCentre)] + moves(to: nameCentre) + [.check(nameCentre), .setValue])
    }

    @Test("type #N with keystrokes: same approach")
    func typeKeystrokesOrder() async {
        #expect(await perform(ApproachCase.elements[2]) == .ok)
        #expect(trace == [.check(documentCentre)] + moves(to: documentCentre) + [.check(documentCentre), .typed])
    }

    @Test("hover: a glide that ends on the point, no button")
    func hover() async {
        #expect(await perform(.hover) == .ok)
        #expect(trace == [.check(ApproachCase.hover.target)] + moves(to: ApproachCase.hover.target))
        #expect(env.pointer.allSatisfy { $0.kind == .moved })
    }

    @Test("scroll: the pointer goes to the window it scrolls, then the notches; over the window already, it stays")
    func scroll() async {
        let centre = ApproachCase.scroll.target
        #expect(await perform(.scroll) == .ok)
        #expect(moved == way(to: centre))
        #expect(env.trace.suffix(3) == [.move(centre), .scroll(centre), .scroll(centre)])

        let over = FakeActorEnvironment()
        over.cursor = CGPoint(x: 50, y: 50)
        #expect(await ActionPerformer(environment: over).perform(.scroll(.down, amount: 1), snapshot: nil) == .ok)
        #expect(over.trace == [.scroll(CGPoint(x: 50, y: 50))])
    }

    @Test("scroll: over something OnlySky may not touch, or a window centre off screen, the pointer stays and the wheel works as before")
    func scrollWithoutMoving() async {
        env.liveHitAt = { _ in .refused }
        #expect(await perform(.scroll) == .ok)
        #expect(env.moves.isEmpty && env.scrolls.count == 2)
        env.liveHitAt = { _ in .bare }
        env.windowFrame = rect(9000, 9000, 100, 100)
        #expect(await perform(.scroll) == .ok)
        #expect(env.moves.isEmpty && env.scrolls.count == 4)
    }

    @Test("keys and typing with no target do not move the pointer", arguments: [
        Action.key(KeyChord(modifiers: [.cmd], key: "return")), .type(element: nil, text: "ciao"),
    ])
    func noTarget(action: Action) async {
        #expect(await perform(ApproachCase(action: action, target: .zero)) == .ok)
        #expect(env.moves.isEmpty && acted)
    }

    @Test("the deltas of each step are measured from the step before, the first from where the pointer was")
    func previousPositions() async {
        #expect(await perform(ApproachCase.clicks[0]) == .ok)
        #expect(env.steps.map { $0.from.map(rounded) } == [origin] + way(to: sendCentre).dropLast())
    }

    // MARK: Nothing happens when a check fails

    @Test("covered when the pointer arrives: no button, no AXPress, no text", arguments: ApproachCase.clicks + ApproachCase.elements + [.drag])
    func coveredOnArrival(test: ApproachCase) async {
        let env = self.env
        env.onMove = {
            env.hitRelation = { _ in .other }
            env.pointHit = { _, _ in PointHit(pid: 200, relation: .outside) }
            env.liveHitAt = { _ in .refused }
        }
        #expect(await perform(test) == .staleTarget)
        #expect(env.moves.last == test.target)
        #expect(!acted)
    }

    @Test("another app came to the front during the glide: nothing is done", arguments:
        ApproachCase.clicks + ApproachCase.elements + [.drag, .scroll])
    func otherAppOnArrival(test: ApproachCase) async {
        let env = self.env
        env.onMove = { env.frontmost = FrontmostApp(name: "Altro", bundleID: "com.other.app", pid: 200) }
        #expect(await perform(test) == .staleTarget)
        #expect(!acted)
    }

    @Test("the element is no longer the judged one on arrival (label, place): nothing is done", arguments:
        [ApproachCase.clicks[0], ApproachCase.clicks[1], ApproachCase.clicks[4]] + ApproachCase.elements,
        [ObservedElement(role: "AXButton", label: "Elimina", frame: rect(100, 100, 80, 30), secure: false), nil])
    func changedOnArrival(test: ApproachCase, now: ObservedElement?) async {
        let env = self.env
        env.onMove = { for target in env.targets.values { target.observed = now } }
        #expect(await perform(test) == .staleTarget)
        #expect(!acted)
    }

    @Test("a field that became secure during the glide gets no text")
    func secureFieldOnArrival() async {
        let env = self.env
        env.onMove = { env.targets[2]!.observed?.secure = true }
        #expect(await perform(ApproachCase.elements[1]) == ActionPerformer.secureRefusal)
        #expect(!acted)
    }

    // MARK: Stopping on the way

    static let everyApproach = ApproachCase.clicks + ApproachCase.elements + [.drag, .scroll, .hover]

    @Test("cancelled on the way: the pointer stops at once and nothing is done", arguments: everyApproach)
    func cancelled(test: ApproachCase) async {
        let env = self.env
        env.onMove = { if env.moves.count == 3 { withUnsafeCurrentTask { $0?.cancel() } } }
        let outcome = await performCancellable(test)
        guard case .failed = outcome else {
            Issue.record("expected a failure, got \(outcome)")
            return
        }
        #expect(moved == Array(way(to: test.target).prefix(3)))
        #expect(env.sleeps.isEmpty)
        #expect(!acted)
    }

    @Test("secure keyboard input coming on on the way: the pointer stops at once and nothing is done", arguments: everyApproach)
    func secureInput(test: ApproachCase) async {
        let env = self.env
        env.onMove = { if env.moves.count == 3 { env.secureInput = .secureEventInput } }
        #expect(await perform(test) == ActionPerformer.secureEventInputRefusal)
        #expect(moved == Array(way(to: test.target).prefix(3)))
        #expect(!acted)
    }

    @Test("a step that cannot be posted: clicks, drags and hovers fail; what does not need the pointer goes on", arguments: everyApproach)
    func stepFails(test: ApproachCase) async {
        env.onPointer = { $0.kind != .moved }
        let outcome = await perform(test)
        switch test.action {
        case .press, .type, .scroll:
            #expect(outcome == .ok)
            #expect(acted)
        default:
            guard case .failed = outcome else {
                Issue.record("expected a failure, got \(outcome)")
                return
            }
            #expect(!acted)
        }
        #expect(env.moves.count == 1)
    }

    // MARK: When there is nothing to glide

    @Test("an element that is not on top is not approached: press refuses, type goes on through Accessibility as before")
    func coveredBefore() async {
        env.hitRelation = { _ in .other }
        #expect(await perform(ApproachCase.elements[0]) == .staleTarget)
        #expect(await perform(ApproachCase.elements[1]) == .ok)
        #expect(env.moves.isEmpty)
        #expect(env.targets[1]!.pressCount == 0 && env.targets[2]!.setValues == ["ciao"])
    }

    @Test("without permission to post events, press and AXValue work without moving the pointer")
    func noPermission() async {
        env.postingAllowed = false
        #expect(await perform(ApproachCase.elements[0]) == .ok)
        #expect(await perform(ApproachCase.elements[1]) == .ok)
        #expect(env.moves.isEmpty)
    }

    @Test("jump, or a pointer whose place is unknown: one move, same checks", arguments: [PointerMotion.jump, .glide])
    func oneMove(motion: PointerMotion) async {
        if motion == .glide { env.cursor = nil }
        #expect(await perform(ApproachCase.clicks[0], motion: motion) == .ok)
        #expect(env.trace == [.check(sendCentre), .move(sendCentre), .pause(ActionPerformer.hoverPauseMs),
                              .check(sendCentre), .down(sendCentre)])
        #expect(env.clock == 1000)
    }

    @Test("the pointer is on the target already: one move, no time spent")
    func alreadyThere() async {
        env.cursor = CGPoint(x: 141, y: 114)
        #expect(await perform(ApproachCase.clicks[0]) == .ok)
        #expect(env.moves == [sendCentre])
        #expect(env.clock == 1000)
    }

    // MARK: Time

    @Test("a glide takes its path's duration, one step every 8 ms")
    func duration() async {
        #expect(await perform(ApproachCase.clicks[0]) == .ok)
        let path = PointerPath(from: origin, to: sendCentre)
        #expect(abs((env.clock - 1000) * 1000 - path.durationMs) < 0.001)
    }

    @Test("calm: the same way in twice the time; the checks and the pause before the click are the same")
    func calm() async {
        #expect(await perform(ApproachCase.clicks[0], motion: .calm) == .ok)
        let path = PointerPath(from: origin, to: sendCentre)
        #expect(abs((env.clock - 1000) * 1000 - path.durationMs * 2) < 0.001)
        #expect(env.moves.count > path.points.count && env.moves.last == sendCentre)
        let around = env.trace.filter { if case .move = $0 { false } else { true } }
        #expect(around == [.check(sendCentre), .pause(ActionPerformer.hoverPauseMs), .check(sendCentre), .down(sendCentre)])
    }

    @Test("late wake-ups skip steps instead of making the glide longer")
    func late() async {
        env.wakeDelays = [0, 0.050, 0.003, 0.030]
        #expect(await perform(ApproachCase.clicks[0]) == .ok)
        let path = PointerPath(from: origin, to: sendCentre)
        #expect(abs((env.clock - 1000) * 1000 - path.durationMs) < 0.001)
        #expect(env.moves.count < path.points.count - 8)
        let distances = env.moves.map { hypot($0.x - origin.x, $0.y - origin.y) }
        #expect(distances == distances.sorted())
        // After the 50 ms delay the pointer is where it should be at that moment, not where it was due.
        let expected = path.point(atMs: 66)
        #expect(hypot(env.moves[1].x - expected.x, env.moves[1].y - expected.y) < 0.001)
        #expect(env.moves.last == sendCentre)
    }

    @Test("a wake-up later than the whole glide lands on the target")
    func veryLate() async {
        env.wakeDelays = [2]
        #expect(await perform(ApproachCase.clicks[0]) == .ok)
        #expect(env.moves == [sendCentre])
        #expect(env.clicks == [sendCentre])
    }

    @Test("the owner moving the mouse meanwhile does not disturb it: same way, click on the exact point")
    func ownerMoves() async {
        let env = self.env
        env.onMove = { env.cursor = CGPoint(x: 20, y: 900) }
        #expect(await perform(ApproachCase.clicks[0]) == .ok)
        #expect(moved == way(to: sendCentre))
        #expect(env.clicks == [sendCentre])
    }
}

@Suite("Glide events (built, never posted)")
struct GlideEventTests {
    @Test("every step is a mouse-moved event with OnlySky's marker, no flags, and deltas that add up to the way")
    func events() throws {
        let path = PointerPath(from: CGPoint(x: 100.4, y: 700.3), to: CGPoint(x: 640, y: 210))
        var previous = path.start
        var (dx, dy) = (Int64(0), Int64(0))
        for point in path.points {
            let event = try #require(EventPoster.makeEvent(.move(to: point), previous: previous))
            #expect(event.type == .mouseMoved)
            #expect(event.getIntegerValueField(.eventSourceUserData) == SyntheticEventMarker.userData)
            #expect(event.flags.intersection(EventPoster.flags(for: [.cmd, .alt, .shift, .ctrl, .fn])).isEmpty)
            #expect(abs(event.location.x - point.x) < 0.01 && abs(event.location.y - point.y) < 0.01)
            dx += event.getIntegerValueField(.mouseEventDeltaX)
            dy += event.getIntegerValueField(.mouseEventDeltaY)
            previous = point
        }
        #expect(dx == 540 && dy == -490)
    }

    @Test("the event tap recognises a glide as OnlySky's; the owner's own moves are not a takeover either")
    func neverOwnerActivity() throws {
        var interpreter = InputInterpreter(activityInterval: 0, clock: { 0 })
        for point in PointerPath(from: .zero, to: CGPoint(x: 900, y: 500)).points {
            let event = try #require(EventPoster.makeEvent(.move(to: point)))
            var raw = try #require(RawInputEvent(type: event.type, event: event))
            #expect(SyntheticEventFilter.isSynthetic(userData: raw.userData))
            #expect(interpreter.interpret(raw) == [])
            raw.userData = 0
            #expect(interpreter.interpret(raw) == [])
        }
    }

    @Test("the owner's keyboard and mouse are never held back while events are posted (double Escape must work)")
    func localEventsStayLive() throws {
        let source = try #require(EventPoster.makeSource())
        #expect(source.userData == SyntheticEventMarker.userData)
        #expect(source.localEventsSuppressionInterval == 0)
        let everything: CGEventFilterMask = [.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents]
        for state in [CGEventSuppressionState.eventSuppressionStateSuppressionInterval, .eventSuppressionStateRemoteMouseDrag] {
            #expect(source.getLocalEventsFilterDuringSuppressionState(state).isSuperset(of: everything))
        }
    }
}

@Suite("SystemActor pointer motion")
struct SystemActorMotionTests {
    @Test("the pointer glides unless asked to jump")
    func options() {
        #expect(SystemActor().pointerMotion == .glide)
        #expect(SystemActor(excludedBundleIDs: []).pointerMotion == .glide)
        #expect(SystemActor(pointerMotion: .jump).pointerMotion == .jump)
        #expect(SystemActor(excludedBundleIDs: [], pointerMotion: .jump).pointerMotion == .jump)
    }

    @Test("asked again at each target: a change counts from the next action")
    func changes() {
        final class Choice: @unchecked Sendable { var motion = PointerMotion.glide }
        let choice = Choice()
        let actor = SystemActor(excludedBundleIDs: [], pointerMotion: choice.motion)
        #expect(actor.pointerMotion == .glide)
        choice.motion = .jump
        #expect(actor.pointerMotion == .jump)
    }
}
