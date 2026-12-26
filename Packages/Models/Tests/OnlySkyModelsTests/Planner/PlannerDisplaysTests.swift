// Several displays: where each screenshot lies, which display it shows, and `look_at_display`. With one display nothing changes.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

private typealias Mapping = ComputerUseMapping

/// A Retina laptop (2×), 1× displays on its left, above and below, a 2× one on its right.
private let laptop = CGRect(x: 0, y: 0, width: 1512, height: 982)
private let left = CGRect(x: -1920, y: -98, width: 1920, height: 1080)
private let right = CGRect(x: 1512, y: 0, width: 2560, height: 1440)
private let above = CGRect(x: 100, y: -768, width: 1024, height: 768)
private let below = CGRect(x: 100, y: 982, width: 1920, height: 1080)
private let all = DisplayLayout([laptop, left, right, above, below])

/// A screenshot of `display` as the capturer takes it: long edge at most 1280.
private func shot(_ display: CGRect, scale: Double = 1, of displays: DisplayLayout = all, _ name: String = "screen") -> CapturedFrame {
    let factor = min(scale, 1280 / max(display.width, display.height))
    let width = Int((display.width * factor).rounded())
    return CapturedFrame(
        jpeg: Data(name.utf8), pixelWidth: width, pixelHeight: Int((display.height * factor).rounded()),
        pointsPerPixel: display.width / Double(width), takenAt: Date(timeIntervalSince1970: 0), origin: display.origin, displays: displays
    )
}

private func clicked(_ x: Double, _ y: Double, on frame: CapturedFrame) throws -> Action? {
    guard case .actions(let actions, _) = try Mapping.call(
        member: "left_click", input: ["coordinate": [.number(x), .number(y)]], geometry: Mapping.Geometry(frame: frame)
    ) else { return nil }
    return actions.first
}

private func click(_ x: Int, _ y: Int, _ id: String = "c1") -> ScriptedCall { ScriptedCall(id, "left_click", #"{"coordinate":[\#(x),\#(y)]}"#) }
private func look(_ name: String, _ id: String = "l1") -> ScriptedCall { ScriptedCall(id, "look_at_display", #"{"display":"\#(name)"}"#, toolset: nil) }

@Suite("Several displays: from the screenshot to the screen")
struct DisplayMappingTests {
    @Test("A click on each display lands on its own point of the screen")
    func clicks() throws {
        #expect(try clicked(640, 360, on: shot(left)) == .clickPoint(x: -960, y: 442))
        #expect(try clicked(0, 0, on: shot(left)) == .clickPoint(x: -1920, y: -98))
        #expect(try clicked(640, 360, on: shot(right, scale: 2)) == .clickPoint(x: 2792, y: 720))
        #expect(try clicked(10, 700, on: shot(right, scale: 2)) == .clickPoint(x: 1532, y: 1400))
        #expect(try clicked(512, 384, on: shot(above)) == .clickPoint(x: 612, y: -384))
        #expect(try clicked(640, 360, on: shot(below)) == .clickPoint(x: 1060, y: 1522))
        #expect(try clicked(640, 401, on: shot(laptop, scale: 2)) == .clickPoint(x: 756, y: 474)) // 473.7
    }

    @Test("Every corner of the picture stays on the display it shows, never on the one beside it", arguments: [
        (left, 1.0), (right, 2.0), (above, 1.0), (below, 1.0), (laptop, 2.0),
    ])
    func corners(display: CGRect, scale: Double) throws {
        let frame = shot(display, scale: scale)
        let geometry = Mapping.Geometry(frame: frame)
        for x in [0, 0.4, Double(frame.pixelWidth) - 1, Double(frame.pixelWidth) - 0.01] {
            for y in [0, 0.4, Double(frame.pixelHeight) - 1, Double(frame.pixelHeight) - 0.01] {
                let point = try Mapping.screenPoint(x: x, y: y, in: geometry)
                #expect(display.contains(CGPoint(x: point.x, y: point.y)), "\(x), \(y)")
            }
        }
    }

    @Test("There and back: a point of the screen, its pixel, the same point", arguments: [(left, 1.0), (right, 2.0), (above, 1.0), (laptop, 2.0)])
    func roundTrip(display: CGRect, scale: Double) throws {
        let frame = shot(display, scale: scale)
        for (dx, dy) in [(3.0, 5.0), (500, 300), (900, 700)] {
            let there = CGPoint(x: display.minX + dx, y: display.minY + dy)
            let pixel = CGPoint(x: (there.x - frame.origin.x) / frame.pointsPerPixel, y: (there.y - frame.origin.y) / frame.pointsPerPixel)
            let back = try Mapping.screenPoint(x: pixel.x, y: pixel.y, in: Mapping.Geometry(frame: frame))
            #expect(back == .init(x: Int(there.x), y: Int(there.y)))
        }
    }

    @Test("Drags and scrolls go through the same conversion")
    func others() throws {
        let geometry = Mapping.Geometry(frame: shot(left))
        #expect(try Mapping.call(member: "left_click_drag", input: ["start_coordinate": [0, 0], "coordinate": [640, 360]], geometry: geometry)
            == .actions([.drag(fromX: -1920, fromY: -98, toX: -960, toY: 442, modifiers: [])], note: nil))
        #expect(try Mapping.call(member: "mouse_move", input: ["coordinate": [1279, 0]], geometry: geometry)
            == .actions([.movePointer(x: -2, y: -98)], note: nil)) // −1.5
    }

    @Test("A place that no screen can have is refused on either side", arguments: [2e6, -2e6, .nan, .infinity])
    func implausible(origin: Double) {
        let geometry = Mapping.Geometry(pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: 1, origin: CGPoint(x: origin, y: 0))
        #expect(throws: ComputerUseMappingError.outOfBounds) { _ = try Mapping.screenPoint(x: 1, y: 1, in: geometry) }
    }
}

@Suite("Several displays: a run")
struct PlannerDisplaysTests {
    private func host(_ frame: CapturedFrame) -> FakeHost {
        let host = FakeHost(pixelWidth: frame.pixelWidth, pixelHeight: frame.pixelHeight, pointsPerPixel: frame.pointsPerPixel)
        (host.origin, host.displays) = (frame.origin, frame.displays)
        return host
    }

    private func run(_ http: FakeHTTP, _ host: FakeHost, _ frame: CapturedFrame?, mode: PlannerMode = .act) async -> PlannerReport {
        await makePlanner(http).runReport(goal: "chiudi la finestra", host: host, observation: frame.map { PlannerObservation(frame: $0) }, mode: mode)
    }

    @Test("One display: byte for byte the request of before", arguments: [PlannerMode.act, .guide])
    func one(mode: PlannerMode) async throws {
        func bodies(_ frame: CapturedFrame) async -> [Data?] {
            let http = FakeHTTP([PlannerSSE.look(), PlannerSSE.done()])
            _ = await run(http, host(frame), frame, mode: mode)
            return http.requests.map(\.httpBody)
        }
        let before = CapturedFrame(jpeg: Data("screen".utf8), pixelWidth: 1280, pixelHeight: 831, pointsPerPixel: 1512.0 / 1280, takenAt: Date())
        let now = await bodies(shot(laptop, scale: 2, of: DisplayLayout([laptop])))
        let then = await bodies(before)
        #expect(now.count == 2 && now == then)
        let body = try #require(now.last ?? nil)
        let json = try JSONSerialization.jsonObject(with: body)
        let sent = SentRequest(json: try #require(json as? [String: Any]))
        #expect(!sent.tools.contains { $0["name"] as? String == "look_at_display" })
        #expect(sent.tools.count == (mode == .act ? PlannerPrompt.tools : PlannerPrompt.guideTools).count)
        #expect(!sent.texts.contains { $0.contains("isplay") })
    }

    @Test("Several: the tool is there from the first request, and every screenshot says which display it shows", arguments: [PlannerMode.act, .guide])
    func several(mode: PlannerMode) async throws {
        let frame = shot(left, of: DisplayLayout([laptop, left, right]))
        let http = FakeHTTP([PlannerSSE.look(), PlannerSSE.done()])
        _ = await run(http, host(frame), frame, mode: mode)
        for index in 0...1 {
            let request = try sentRequest(http, index)
            #expect(request.tools.last?["name"] as? String == "look_at_display")
            let result = try #require(request.content(-1).first)
            #expect(resultTexts(result) == [#"This is the display "left". The others: "main", "right"."#])
            #expect(resultImages(result).count == 1)
        }
        // The rest of the stable prefix is as with one.
        let request = try sentRequest(http, 0)
        #expect(request.tools.count == (mode == .act ? PlannerPrompt.tools : PlannerPrompt.guideTools).count + 1)
        #expect(request.system.first?["text"] as? String == (mode == .act ? PlannerPrompt.system : PlannerPrompt.guideSystem))
    }

    @Test("With no screen to start from, the host says whether there are others")
    func noObservation() async throws {
        let http = FakeHTTP([PlannerSSE.look(), PlannerSSE.done()])
        _ = await run(http, host(shot(laptop, scale: 2)), nil)
        #expect(try sentRequest(http, 0).tools.last?["name"] as? String == "look_at_display")
        #expect(try sentRequest(http, 1).tools.last?["name"] as? String == "look_at_display")
    }

    @Test("Another display is looked at by name, then clicked where it lies")
    func lookThenClick() async throws {
        let http = FakeHTTP([PlannerSSE.calls(look("left")), PlannerSSE.calls(click(640, 360)), PlannerSSE.done()])
        let host = host(shot(laptop, scale: 2))
        host.displayFrames["left"] = shot(left, "other")
        _ = await run(http, host, shot(laptop, scale: 2))
        #expect(host.displaysLookedAt == ["left"])
        #expect(host.performed == [.clickPoint(x: -960, y: 442)])
        let seen = try #require(try sentRequest(http, 1).content(-1).first)
        #expect(resultImages(seen) == [Data("other".utf8).base64EncodedString()])
        #expect(resultTexts(seen) == [#"This is the display "left". The others: "main", "right", "above", "below"."#])
        // After the click the screen is that of the window in front again, and says so.
        let after = try #require(try sentRequest(http, 2).content(-1).first)
        #expect(resultTexts(after).last == #"This is the display "main". The others: "left", "right", "above", "below"."#)
    }

    @Test("A click written beside the look waits: its pixels were of another picture")
    func notSeenYet() async throws {
        let http = FakeHTTP([PlannerSSE.calls(look("left"), click(640, 360)), PlannerSSE.done()])
        let host = host(shot(laptop, scale: 2))
        host.displayFrames["left"] = shot(left, "other")
        _ = await run(http, host, shot(laptop, scale: 2))
        #expect(host.performed.isEmpty)
        let results = try sentRequest(http, 1).content(-1)
        #expect(results.count == 2 && resultTexts(results[1]) == [PlannerMessages.screenshotNotSeenYet])
    }

    @Test("So does one after a screenshot that followed the window to another display")
    func windowMoved() async throws {
        let http = FakeHTTP([PlannerSSE.calls(ScriptedCall("s1", "screenshot"), click(640, 360)), PlannerSSE.calls(click(640, 360)), PlannerSSE.done()])
        let host = host(shot(right, scale: 2))
        _ = await run(http, host, shot(laptop, scale: 2))
        #expect(host.performed == [.clickPoint(x: 2792, y: 720)]) // the second, on the picture it was chosen from
        #expect(resultTexts(try sentRequest(http, 1).content(-1)[1]) == [PlannerMessages.screenshotNotSeenYet])
    }

    @Test("On the same display a click beside a screenshot goes on as before")
    func sameDisplay() async {
        let http = FakeHTTP([PlannerSSE.calls(ScriptedCall("s1", "screenshot"), click(640, 360)), PlannerSSE.done()])
        let host = host(shot(left))
        _ = await run(http, host, shot(left))
        #expect(host.performed == [.clickPoint(x: -960, y: 442)])
    }

    @Test("A name that is not there: nothing is captured, and the model is told")
    func unknownName() async throws {
        let http = FakeHTTP([PlannerSSE.calls(look("above", "a"), look("", "b")), PlannerSSE.done()])
        let host = host(shot(laptop, scale: 2, of: DisplayLayout([laptop, left])))
        _ = await run(http, host, shot(laptop, scale: 2, of: DisplayLayout([laptop, left])))
        let results = try sentRequest(http, 1).content(-1)
        #expect(results.first?["is_error"] as? Bool == true)
        #expect(resultTexts(results[0]) == [PlannerMessages.noSuchDisplay])
        #expect(host.captures == 0)
    }

    @Test("A zoom on another display asks for its own part of the screen")
    func zoom() async {
        let http = FakeHTTP([PlannerSSE.calls(ScriptedCall("z1", "zoom", #"{"region":[100,100,300,200]}"#)), PlannerSSE.done()])
        let host = host(shot(left))
        host.zoomFrame = shot(left, "zoomed")
        _ = await run(http, host, shot(left))
        #expect(host.zoomRegions == [CGRect(x: -1770, y: 52, width: 300, height: 150)])
    }

    @Test("Without a capture of its own, a zoom is never cut from a picture of another display")
    func zoomElsewhere() async throws {
        let http = FakeHTTP([PlannerSSE.calls(ScriptedCall("z1", "zoom", #"{"region":[100,100,300,200]}"#)), PlannerSSE.done()])
        let host = host(shot(laptop, scale: 2))
        host.frameJPEG = twoColourJPEG(width: 1280, height: 720)
        _ = await run(http, host, shot(left))
        let result = try #require(try sentRequest(http, 1).content(-1).first)
        #expect(resultTexts(result) == [PlannerMessages.zoomFailed] && resultImages(result).isEmpty)
    }

    @Test("Nor shown once the displays have changed: the same place may be another display's by now")
    func zoomAfterChange() async throws {
        let http = FakeHTTP([PlannerSSE.calls(ScriptedCall("z1", "zoom", #"{"region":[100,100,300,200]}"#)), PlannerSSE.done()])
        let host = host(shot(right, scale: 2))
        host.zoomFrame = shot(right, scale: 2, of: DisplayLayout([laptop, right]), "zoomed")
        _ = await run(http, host, shot(right, scale: 2))
        let result = try #require(try sentRequest(http, 1).content(-1).first)
        #expect(resultTexts(result) == [PlannerMessages.zoomFailed] && resultImages(result).isEmpty)
    }

    @Test("Marks and drawings lie on the display they were chosen on")
    func marks() async {
        let http = FakeHTTP([
            PlannerSSE.calls(
                ScriptedCall("p1", "point_at", #"{"x":640,"y":360,"note":"Qui"}"#, toolset: nil),
                ScriptedCall("d1", "draw_on_screen", #"{"mode":"add","marks":[{"shape":"rectangle","at":[100,100,300,200],"text":"questo"}]}"#, toolset: nil),
                ScriptedCall("d2", "draw_on_screen", #"{"mode":"add","marks":[{"shape":"rectangle","at":[100,600,300,718],"text":"questo"}]}"#, toolset: nil)
            ),
            PlannerSSE.done(),
        ])
        let host = host(shot(above))
        _ = await run(http, host, shot(CGRect(x: -1920, y: -1080, width: 1920, height: 1080)))
        #expect(host.points.map(\.point) == [CGPoint(x: -960, y: -540)])
        let regions = [CGRect(x: -1770, y: -930, width: 300, height: 150), CGRect(x: -1770, y: -180, width: 300, height: 177)]
        #expect(host.drawn == [
            .add(ScreenDrawing(marks: [.init(.rectangle(regions[0])), .init(.label("questo", at: CGPoint(x: -1620, y: -758)))])),
            // No room under it on that display: over it.
            .add(ScreenDrawing(marks: [.init(.rectangle(regions[1])), .init(.label("questo", at: CGPoint(x: -1620, y: -202)))])),
        ])
    }

    @Test("The model that takes over is told which display its first screen is")
    func escalation() async throws {
        let http = FakeHTTP([PlannerSSE.calls(click(640, 360)), PlannerSSE.done()])
        let host = host(shot(left))
        _ = await makePlanner(http, models: PlannerModels(escalateAfterSteps: 1)).runReport(
            goal: "vai avanti", host: host, observation: PlannerObservation(frame: shot(left)))
        let taken = try sentRequest(http, 1)
        #expect(taken.model == "claude-opus-5-6")
        #expect(taken.tools.last?["name"] as? String == "look_at_display")
        #expect(taken.texts.contains(#"This is the display "left". The others: "main", "right", "above", "below"."#))
    }

    @Test("The request sent ahead is still the run's own")
    func ahead() async throws {
        let http = FakeHTTP([PlannerSSE.done()])
        let planner = makePlanner(http)
        var observation = PlannerObservation(frame: shot(left))
        observation.ahead = planner.askAhead(goal: "vai", startEscalated: false, context: nil, alreadyDone: nil, observation: observation, mode: .act)
        let report = await planner.runReport(goal: "vai", host: host(shot(left)), observation: observation)
        #expect(report.ending == .replied && http.requests.count == 1)
    }
}
