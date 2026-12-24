// `draw_on_screen`: marks and a card over the apps, in both modes. A picture for the owner: it reaches the host's
// `draw(_:)` and nothing else; what is wrong with a call is said precisely, and nothing of it is drawn.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyModels

private let goal = "cerchia i due errori"

private func screen(ppp: Double = 1) -> PlannerObservation {
    PlannerObservation(frame: CapturedFrame(
        jpeg: Data("screen".utf8), pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: ppp, takenAt: Date(timeIntervalSince1970: 0)
    ))
}

private func draw(_ input: String, _ id: String = "d1") -> ScriptedCall { ScriptedCall(id, "draw_on_screen", input, toolset: nil) }

private func run(
    _ http: FakeHTTP, _ host: FakeHost, observation: PlannerObservation? = screen(), mode: PlannerMode = .act
) async -> PlannerReport {
    await makePlanner(http).runReport(goal: goal, host: host, observation: observation, mode: mode)
}

/// The result of one call, and what the host was asked to draw.
private func answer(_ input: String, host: FakeHost = FakeHost(), observation: PlannerObservation? = screen()) async throws -> (text: String, isError: Bool) {
    let http = FakeHTTP([PlannerSSE.calls(draw(input)), PlannerSSE.done()])
    _ = await run(http, host, observation: observation)
    let result = try #require(try sentRequest(http, 1).content(-1).first)
    return (resultTexts(result).joined(), result["is_error"] as? Bool == true)
}

@Suite("draw_on_screen: the call")
struct PlannerDrawingTests {
    @Test("offered in both modes, the same tool, before read_text and tell_user", arguments: [PlannerMode.act, .guide])
    func offered(mode: PlannerMode) async throws {
        let http = FakeHTTP(PlannerSSE.done())
        _ = await run(http, FakeHost(), mode: mode)
        let names = try sentRequest(http, 0).tools.compactMap { $0["name"] as? String }
        #expect(Array(names.suffix(3)) == ["draw_on_screen", "read_text", "tell_user"])
        let tools = [PlannerPrompt.tools, PlannerPrompt.guideTools].map { list in list.first { $0["name"]?.stringValue == "draw_on_screen" } }
        #expect(tools[0] != nil && tools[0] == tools[1])
        #expect((mode == .act ? PlannerPrompt.system : PlannerPrompt.guideSystem).contains("draw_on_screen"))
    }

    @Test("every shape reaches the host in screen points, with its colour; blue when none is named", arguments: [PlannerMode.act, .guide])
    func shapes(mode: PlannerMode) async throws {
        let http = FakeHTTP([
            PlannerSSE.calls(draw("""
            {"mode":"add","marks":[{"shape":"circle","at":[100,50,300,150],"color":"red"},{"shape":"rectangle","at":[300,150,100,50]},
            {"shape":"underline","at":[10,20,110,40],"color":"green"},{"shape":"arrow","at":[0,0,1280,800],"color":"orange"},
            {"shape":"label","at":[640,400],"text":" Qui\\n c'è l'errore "}]}
            """)),
            PlannerSSE.done("Li ho segnati."),
        ])
        let host = FakeHost()
        let report = await run(http, host, observation: screen(ppp: 1.5), mode: mode)
        #expect(host.drawn == [.add(ScreenDrawing(marks: [
            .init(.circle(CGRect(x: 150, y: 75, width: 300, height: 150)), colour: .red),
            .init(.rectangle(CGRect(x: 150, y: 75, width: 300, height: 150))),
            .init(.underline(CGRect(x: 15, y: 30, width: 150, height: 30)), colour: .green),
            .init(.arrow(from: .zero, to: CGPoint(x: 1919, y: 1199)), colour: .orange),
            .init(.label("Qui c'è l'errore", at: CGPoint(x: 960, y: 600))),
        ]))])
        #expect(host.performed.isEmpty && host.confirmSummaries.isEmpty)
        #expect(report.ending == .replied && report.actionsPerformed == 0)
        let result = try #require(try sentRequest(http, 1).content(-1).first)
        #expect(result["is_error"] == nil)
        #expect(resultTexts(result) == ["Disegnato. Sullo schermo ora: 5 segni. I tuoi screenshot non li mostrano."])
    }

    @Test("words given with a shape are written beside it: under a region, over it at the bottom edge, at an arrow's tail")
    func wordsBeside() async {
        let http = FakeHTTP([
            PlannerSSE.calls(draw("""
            {"mode":"replace","marks":[{"shape":"circle","at":[100,100,200,200],"text":"Prezzo","color":"red"},
            {"shape":"rectangle","at":[100,700,200,795],"text":"Totale"},{"shape":"arrow","at":[400,400,500,500],"text":"Da qui"}]}
            """)),
            PlannerSSE.done(),
        ])
        let host = FakeHost()
        _ = await run(http, host)
        guard case .replace(let drawing)? = host.drawn.first else { return #expect(Bool(false), "nothing drawn") }
        let words = drawing.marks.compactMap { mark -> String? in
            guard case .label(let text, let at) = mark.shape else { return nil }
            return "\(text) \(Int(at.x)),\(Int(at.y)) \(mark.colour)"
        }
        #expect(words == ["Prezzo 150,230 red", "Totale 150,678 blue", "Da qui 400,400 blue"])
    }

    @Test("a card needs no screenshot: title, rows ticked, to do or plain; long words are clipped")
    func card() async throws {
        let host = FakeHost()
        let long = String(repeating: "a", count: 130)
        let reply = try await answer(
            #"{"mode":"add","card":{"title":"Spesa","color":"green","rows":[{"text":"Pane","done":true},{"text":"Latte","done":false},{"text":"\#(long)"}]}}"#,
            host: host, observation: nil
        )
        #expect(host.drawn == [.add(ScreenDrawing(card: .init(
            title: "Spesa", rows: [.init("Pane", done: true), .init("Latte", done: false), .init(String(repeating: "a", count: 99) + "…")], colour: .green
        )))])
        #expect(!reply.isError)
        #expect(reply.text == "Disegnato. Sullo schermo ora: scheda «Spesa» (3 righe). I tuoi screenshot non li mostrano.")
    }

    @Test("clear takes everything away, with no screenshot; the result says the screen is clean")
    func clear() async throws {
        let host = FakeHost()
        let reply = try await answer(#"{"mode":"clear"}"#, host: host, observation: nil)
        #expect(host.drawn == [.clear])
        #expect(reply.text == "Tolto tutto: sullo schermo non c'è più nulla di disegnato." && !reply.isError)
    }

    @Test("what is wrong is said precisely, and nothing is drawn", arguments: [
        (#"{}"#, "mode deve essere add, replace o clear"),
        (#"{"mode":"paint"}"#, "mode deve essere add, replace o clear"),
        (#"{"mode":"add"}"#, "servono marks, card o tutti e due"),
        (#"{"mode":"add","marks":[]}"#, "servono marks, card o tutti e due"),
        (#"{"mode":"add","marks":{"shape":"circle"}}"#, "marks deve essere una lista"),
        (#"{"mode":"add","marks":[{"shape":"star","at":[1,1,50,50]}]}"#, "segno 1: shape deve essere circle, rectangle, underline, arrow o label"),
        (#"{"mode":"add","marks":[{"shape":"circle","at":[1,1,50,50]},{"shape":"circle","at":[1,1]}]}"#, "segno 2: at deve essere [x0, y0, x1, y1]"),
        (#"{"mode":"add","marks":[{"shape":"label","at":[1,1,2,2],"text":"Qui"}]}"#, "segno 1: at deve essere [x, y]"),
        (#"{"mode":"add","marks":[{"shape":"label","at":[1,1]}]}"#, "segno 1: manca text"),
        (#"{"mode":"add","marks":[{"shape":"circle","at":[1,1,1281,50]}]}"#, "segno 1: fuori dallo screenshot (1280 × 800 pixel)"),
        (#"{"mode":"add","marks":[{"shape":"arrow","at":[-1,1,50,50]}]}"#, "segno 1: fuori dallo screenshot (1280 × 800 pixel)"),
        (#"{"mode":"add","marks":[{"shape":"rectangle","at":[10,10,13,50]}]}"#, "segno 1: troppo piccolo, almeno 8 pixel per lato"),
        (#"{"mode":"add","marks":[{"shape":"arrow","at":[10,10,15,15]}]}"#, "segno 1: freccia troppo corta, almeno 20 pixel"),
        (#"{"mode":"add","marks":[{"shape":"circle","at":[1,1,50,50],"color":"pink"}]}"#, "segno 1: color deve essere blue, red, orange o green"),
        (#"{"mode":"add","card":{"title":"  "}}"#, "manca il title della scheda"),
        (#"{"mode":"add","card":{"title":"Spesa","rows":[{"text":"Pane"},{"done":true}]}}"#, "riga 2 della scheda: manca text"),
        (#"{"mode":"add","card":{"title":"Spesa","color":"pink"}}"#, "scheda: color deve essere blue, red, orange o green"),
    ])
    func invalid(input: String, reason: String) async throws {
        let host = FakeHost()
        let reply = try await answer(input, host: host)
        #expect(reply.isError)
        #expect(reply.text == "Disegno non valido: \(reason). Nulla è cambiato sullo schermo.")
        #expect(host.drawn.isEmpty)
    }

    @Test("too many marks or rows in one call are refused with the count")
    func tooManyInOneCall() async throws {
        let marks = Array(repeating: #"{"shape":"circle","at":[1,1,50,50]}"#, count: 13).joined(separator: ",")
        #expect(try await answer(#"{"mode":"add","marks":[\#(marks)]}"#).text.contains("13 segni, al massimo 12"))
        let rows = Array(repeating: #"{"text":"riga"}"#, count: 9).joined(separator: ",")
        #expect(try await answer(#"{"mode":"add","card":{"title":"Lista","rows":[\#(rows)]}}"#).text.contains("9 righe nella scheda, al massimo 8"))
    }

    @Test("added to what is up; past the limit nothing changes and the model learns how many there are")
    func adding() async throws {
        let six = Array(repeating: #"{"shape":"circle","at":[1,1,50,50]}"#, count: 7).joined(separator: ",")
        let input = #"{"mode":"add","marks":[\#(six)]}"#
        let http = FakeHTTP([
            PlannerSSE.calls(draw(input), draw(#"{"mode":"add","card":{"title":"Errori"}}"#, "d2")), PlannerSSE.calls(draw(input)), PlannerSSE.done(),
        ])
        _ = await run(http, FakeHost())
        let first = try sentRequest(http, 1).content(-1).map(resultTexts)
        #expect(first.last == ["Disegnato. Sullo schermo ora: 7 segni e scheda «Errori». I tuoi screenshot non li mostrano."])
        let second = try #require(try sentRequest(http, 2).content(-1).first)
        #expect(second["is_error"] as? Bool == true)
        #expect(resultTexts(second) == ["Troppi segni: sullo schermo ce ne sono già 7, al massimo 12 in tutto. Nulla è cambiato: usa mode replace, o meno segni."])
    }

    @Test("marks need the screen as it is now: a screenshot already seen, and no action before them in the same response")
    func needScreen() async throws {
        let input = #"{"mode":"add","marks":[{"shape":"circle","at":[1,1,50,50]}]}"#
        #expect(try await answer(input, observation: nil).text == PlannerMessages.noScreenshotYet)
        let click = ScriptedCall("c1", "left_click", #"{"coordinate":[10,20]}"#)
        let http = FakeHTTP([PlannerSSE.calls(click, draw(input), draw(#"{"mode":"add","card":{"title":"Punti"}}"#, "d2")), PlannerSSE.done()])
        let host = FakeHost()
        _ = await run(http, host)
        let results = try sentRequest(http, 1).content(-1).map(resultTexts)
        #expect(results[1] == [PlannerMessages.markAfterAction])
        // Nothing depends on a drawing: the calls after a refused one run.
        #expect(host.drawn == [.add(ScreenDrawing(card: .init(title: "Punti")))])
    }

    @Test("a host without drawings says so; the run goes on")
    func unavailable() async throws {
        let host = FakeHost()
        host.refusesDrawings = true
        let reply = try await answer(#"{"mode":"add","card":{"title":"Spesa"}}"#, host: host)
        #expect(reply.isError && reply.text == PlannerMessages.drawingUnavailable)
        struct MinimalHost: PlannerHost {
            func captureFrame() async throws -> CapturedFrame { throw CancellationError() }
            func perform(_ action: Action) async -> PlannerActionResult { .performed(.ok) }
        }
        #expect(await MinimalHost().draw(.clear) == .unavailable)
    }
}
