// zoom (computer_toolset_20260801): a closer look at a region of the latest screenshot. Read-only, so it
// needs no contract action: the host's own region capture when it has one (`captureZoom`), otherwise a
// crop of a regular frame. Coordinates after it stay in the full screenshot's pixels.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

private let goal = "cosa c'è scritto in piccolo qui?"
private let haltText = "Not executed: an earlier computer action in this turn failed."

private func zoom(_ region: String, id: String = "z1") -> ScriptedCall {
    ScriptedCall(id, "zoom", #"{"region":\#(region)}"#)
}

@Suite("Computer use: zoom")
struct PlannerZoomTests {
    private let geometry = ComputerUseMapping.Geometry(pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: 1.125)

    @Test("zoom maps a region inside the screenshot to whole pixels covering it")
    func mapping() throws {
        let call = try ComputerUseMapping.call(member: "zoom", input: ["region": [100.4, 200.6, 400.2, 350.9]], geometry: geometry)
        #expect(call == .zoom(.init(x: 100, y: 200, width: 301, height: 151)))
        let whole = try ComputerUseMapping.call(member: "zoom", input: ["region": [0, 0, 1280, 800]], geometry: geometry)
        #expect(whole == .zoom(.init(x: 0, y: 0, width: 1280, height: 800)))
    }

    @Test("zoom refuses a region outside the screenshot", arguments: [
        [-1, 0, 10, 10], [0, -5, 10, 10], [0, 0, 1281, 10], [0, 0, 10, 801],
    ])
    func outside(region: [Int]) {
        #expect(throws: ComputerUseMappingError.outOfBounds) {
            _ = try ComputerUseMapping.call(member: "zoom", input: ["region": .array(region.map { .integer($0) })], geometry: geometry)
        }
    }

    @Test("zoom refuses an inverted or empty region, the wrong count, a non-number or no region", arguments: [
        #"{"region":[10,10,5,20]}"#, #"{"region":[10,10,10,20]}"#, #"{"region":[0,0,10]}"#, #"{"region":[0,0,10,10,10]}"#,
        #"{"region":[0,0,"a",10]}"#, #"{"region":"0,0,10,10"}"#, "{}",
    ])
    func invalid(input: String) throws {
        let value = try JSONDecoder().decode(JSONValue.self, from: Data(input.utf8))
        #expect(throws: ComputerUseMappingError.invalidInput("zoom")) {
            _ = try ComputerUseMapping.call(member: "zoom", input: value, geometry: geometry)
        }
    }

    @Test("zoom is enabled: it is no longer withheld in the toolset configs")
    func enabled() async throws {
        #expect(ComputerUseMapping.enabledMembers.contains("zoom"))
        let http = FakeHTTP(PlannerSSE.done())
        _ = await makePlanner(http).run(goal: goal, host: FakeHost())
        let configs = try #require(try sentRequest(http, 0).tools.first?["configs"] as? [String: Any])
        #expect(configs["zoom"] == nil)
        #expect(configs["cursor_position"] != nil)
    }

    @Test("without a host capture, zoom crops a fresh frame to the region, scaled up at most twice, as the only content of a non-error result")
    func crop() async throws {
        let http = FakeHTTP([PlannerSSE.look(), PlannerSSE.calls(zoom("[200,0,300,50]")), PlannerSSE.done()])
        let host = FakeHost(pixelWidth: 400, pixelHeight: 200, pointsPerPixel: 1)
        host.frameJPEG = twoColourJPEG(width: 400, height: 200)
        let report = await makePlanner(http).runReport(goal: goal, host: host)
        #expect(report.ending == .replied)
        #expect(host.captures == 2)
        #expect(host.zoomRegions == [CGRect(x: 200, y: 0, width: 100, height: 50)])
        let result = try #require(try sentRequest(http, 2).content(-1).first)
        #expect(result["is_error"] == nil)
        #expect(result["toolset_name"] as? String == "computer")
        #expect(resultTexts(result).isEmpty)
        let images = resultImages(result)
        try #require(images.count == 1)
        let data = try #require(Data(base64Encoded: images[0]))
        let decoded = try #require(decodedJPEG(data))
        #expect(decoded.width == 200 && decoded.height == 100)
        #expect(decoded.centre.b > 180 && decoded.centre.r < 80)
        #expect(report.actionsPerformed == 0)
    }

    @Test("a small region is scaled to fit the usual screenshot size only up to twice; a wide one fits within it")
    func scaling() throws {
        let jpeg = twoColourJPEG(width: 400, height: 200)
        let geometry = ComputerUseMapping.Geometry(pixelWidth: 400, pixelHeight: 200, pointsPerPixel: 1)
        let small = try #require(PlannerZoom.crop(jpeg: jpeg, region: .init(x: 0, y: 0, width: 10, height: 10), geometry: geometry))
        #expect(decodedJPEG(small).map { [$0.width, $0.height] } == [20, 20])
        let wide = try #require(PlannerZoom.crop(jpeg: jpeg, region: .init(x: 0, y: 0, width: 300, height: 50), geometry: geometry))
        #expect(decodedJPEG(wide).map { [$0.width, $0.height] } == [400, 67])
        let red = try #require(PlannerZoom.crop(jpeg: jpeg, region: .init(x: 0, y: 50, width: 100, height: 100), geometry: geometry))
        let centre = try #require(decodedJPEG(red)).centre
        #expect(centre.r > 180 && centre.b < 80)
    }

    @Test("a frame of another size than the screenshot is cropped in proportion")
    func proportion() throws {
        let jpeg = twoColourJPEG(width: 800, height: 400)
        let geometry = ComputerUseMapping.Geometry(pixelWidth: 400, pixelHeight: 200, pointsPerPixel: 1)
        let blue = try #require(PlannerZoom.crop(jpeg: jpeg, region: .init(x: 300, y: 0, width: 100, height: 100), geometry: geometry))
        let decoded = try #require(decodedJPEG(blue))
        #expect(decoded.width == 200 && decoded.height == 200)
        #expect(decoded.centre.b > 180 && decoded.centre.r < 80)
    }

    @Test("data that is not an image cannot be cropped")
    func notAnImage() {
        let geometry = ComputerUseMapping.Geometry(pixelWidth: 400, pixelHeight: 200, pointsPerPixel: 1)
        #expect(PlannerZoom.crop(jpeg: Data("frame-1".utf8), region: .init(x: 0, y: 0, width: 10, height: 10), geometry: geometry) == nil)
    }

    @Test("the host's region capture is used when it has one: region in screen points, its image returned as is, no regular capture")
    func hostCapture() async throws {
        let http = FakeHTTP([PlannerSSE.look(), PlannerSSE.calls(zoom("[10,20,110,70]")), PlannerSSE.done()])
        let host = FakeHost(pointsPerPixel: 2)
        host.zoomFrame = CapturedFrame(jpeg: Data("zoomed".utf8), pixelWidth: 1280, pixelHeight: 640, pointsPerPixel: 0.15, takenAt: Date(timeIntervalSince1970: 0))
        _ = await makePlanner(http).runReport(goal: goal, host: host)
        #expect(host.zoomRegions == [CGRect(x: 20, y: 40, width: 200, height: 100)])
        #expect(host.captures == 1)
        let result = try #require(try sentRequest(http, 2).content(-1).first)
        #expect(resultImages(result) == [Data("zoomed".utf8).base64EncodedString()])
        #expect(result["is_error"] == nil)
    }

    @Test("zoom changes nothing: a click after it still maps with the full screenshot's geometry")
    func geometryKept() async {
        let http = FakeHTTP([
            PlannerSSE.look(), PlannerSSE.calls(zoom("[0,0,100,100]"), ScriptedCall("c1", "left_click", #"{"coordinate":[100,100]}"#)), PlannerSSE.done(),
        ])
        let host = FakeHost()
        host.zoomFrame = CapturedFrame(jpeg: Data("zoomed".utf8), pixelWidth: 50, pixelHeight: 50, pointsPerPixel: 9, takenAt: Date(timeIntervalSince1970: 0))
        _ = await makePlanner(http).runReport(goal: goal, host: host)
        #expect(host.performed == [.clickPoint(x: 113, y: 113)])
    }

    @Test("zoom before any screenshot is refused like other input, and nothing is captured")
    func blind() async throws {
        let http = FakeHTTP([PlannerSSE.calls(zoom("[0,0,10,10]")), PlannerSSE.done()])
        let host = FakeHost()
        _ = await makePlanner(http).runReport(goal: goal, host: host)
        #expect(host.captures == 0)
        #expect(host.zoomRegions.isEmpty)
        let result = try #require(try sentRequest(http, 1).content(-1).first)
        #expect(result["is_error"] as? Bool == true)
        #expect(resultTexts(result) == [PlannerMessages.noScreenshotYet])
    }

    @Test("a frame that cannot be cropped: an error result with no image, the batch halts, no screenshot is attached")
    func cropFails() async throws {
        let http = FakeHTTP([
            PlannerSSE.look(), PlannerSSE.calls(zoom("[0,0,10,10]"), ScriptedCall("c1", "left_click", #"{"coordinate":[100,100]}"#)), PlannerSSE.done(),
        ])
        let host = FakeHost()
        _ = await makePlanner(http).runReport(goal: goal, host: host)
        #expect(host.performed.isEmpty)
        let third = try sentRequest(http, 2)
        let results = third.content(-1)
        try #require(results.count == 2)
        #expect(results[0]["is_error"] as? Bool == true)
        #expect(resultTexts(results[0]) == [PlannerMessages.zoomFailed])
        #expect(resultImages(results[0]).isEmpty)
        #expect(resultTexts(results[1]) == [haltText])
        #expect(third.imageData.count == 1)
    }

    @Test("turns of zoom alone are steps, not screenshot-only turns: three in a row do not end the run")
    func zoomTurns() async {
        let http = FakeHTTP([
            PlannerSSE.look(), PlannerSSE.calls(zoom("[0,0,10,10]", id: "a")), PlannerSSE.calls(zoom("[0,0,10,10]", id: "b")),
            PlannerSSE.calls(zoom("[0,0,10,10]", id: "c")), PlannerSSE.done(),
        ])
        let host = FakeHost()
        host.zoomFrame = CapturedFrame(jpeg: Data("zoomed".utf8), pixelWidth: 10, pixelHeight: 10, pointsPerPixel: 1, takenAt: Date(timeIntervalSince1970: 0))
        let report = await makePlanner(http).runReport(goal: goal, host: host)
        #expect(report.ending == .replied)
        #expect(http.requests.count == 5)
    }

    @Test("a capture failing during zoom ends the run like a failed screenshot")
    func captureFails() async {
        let http = FakeHTTP([PlannerSSE.look(), PlannerSSE.calls(zoom("[0,0,10,10]")), PlannerSSE.done()])
        let host = FakeHost()
        host.failCaptureAt = 2
        let report = await makePlanner(http).runReport(goal: goal, host: host)
        #expect(report.essentials == PlannerReport(outcome: .failed(PlannerMessages.captureFailed), ending: .failed, finalText: nil))
    }
}
