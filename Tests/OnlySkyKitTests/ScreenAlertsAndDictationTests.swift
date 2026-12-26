// What is dictated goes to no model, not even in the picture that an alert takes of the screen: none while a dictation goes on, none afterwards while
// its text is still in a window. The alert waits, and goes on by itself.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("Alerts that look at the screen, and what is dictated")
struct ScreenAlertsAndDictationTests {
    private static let textEdit = OpenApp(name: "TextEdit", bundleID: "com.apple.TextEdit")
    private static let dictated = "La password della banca è rosa"
    private static let untold: [([String], String)] = [([], "Finestra"), (["File", "Modifica", "Inserisci", "100%"], "Finestra"), (["File", "Modifica"], dictated)]
    private static let bar = PlannerAlert(.screen("la barra è piena", app: nil))
    private static let waits = "Quello che hai dettato può essere ancora in una finestra: finché c'è non guardo lo schermo per i tuoi avvisi."

    private struct Room {
        let rig: ListeningRig
        let desk = AlertDesk()
        let judge = FakeScreenJudge(false)
        let screen = ChangingScreen()
        let writer = DictationWriter(DictationWriter.Screen())

        /// An alert that has looked once, then a dictation with one sentence in it.
        init() async throws {
            desk.open(textEdit)
            desk.front.withLock { $0 = FrontWindow(bundleID: textEdit.bundleID, appName: textEdit.name, frame: CGRect(x: 0, y: 0, width: 800, height: 600)) }
            let (desk, judge, writer) = (desk, judge, writer)
            rig = try await ListeningRig.make(
                ["avvisami quando la barra è piena", "inizia a dettare", "la password della banca è rosa", "fine dettatura"], judge: FakeJudge([.forAssistant]), mode: .act,
                actor: writer.actor, escalation: testEscalation(FakePlanner([.setAlert(bar)]), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
                spokenReplies: false, capturer: screen, wiring: { deps in
                    desk.wiring(judge: judge)(&deps)
                    deps.ui = writer
                }, tuning: { timing in
                    AlertDesk.quick(&timing)
                    (timing.dictationPollMs, timing.numbersPollMs) = (5, 10)
                }
            )
            let session = rig.session
            #expect(await rig.hearTurn(0))
            #expect(await eventually { judge.questions.count == 1 })
            #expect(await rig.hearTurn(1))
            #expect(await eventually { session.isDictating })
            await rig.hear(2)
            #expect(await eventually { writer.text.contains("password della banca") })
        }

        func endDictation() async {
            await rig.hear(3)
            #expect(await eventually { !rig.session.isDictating })
        }

        /// The windows of the app dictated into have been.
        func isRead() async -> Bool { await eventually { desk.windows.reads.contains(textEdit.bundleID) } }

        /// A look is due again, and round after round there is none: not even a picture.
        func looksAtNothing() async -> Bool {
            let before = (judge.questions.count, screen.captures)
            rig.harness.advance(seconds: 60)
            for _ in 0..<3 { guard await desk.looksAgain(\.lockLooks) else { return false } }
            return (judge.questions.count, screen.captures) == before
        }

        func looksAgain() async -> Bool {
            let before = judge.questions.count
            rig.harness.advance(seconds: 100)
            return await eventually { judge.questions.count > before }
        }
    }

    @Test("Not while dictating; the text gone, it goes on")
    func during() async throws {
        let room = try await Room()
        #expect(await room.looksAtNothing())
        #expect(room.rig.session.isDictating && room.rig.session.alerts.count == 1)
        room.desk.windows.show([Self.dictated], in: Self.textEdit)
        await room.endDictation()
        #expect(await room.isRead())
        room.desk.windows.show(["Un altro documento"], in: Self.textEdit)
        #expect(await room.looksAgain())
    }

    @Test("Deleted before the next look is due: read as the dictation ends, it is known to have gone")
    func deletedSoon() async throws {
        let room = try await Room()
        room.desk.windows.show([Self.dictated], in: Self.textEdit)
        await room.endDictation()
        #expect(await room.isRead())
        room.desk.windows.show([], in: Self.textEdit)
        #expect(await room.looksAgain())
    }

    /// A page of Google Docs draws its text by itself, and may be named after its first line.
    @Test("An app whose windows never told it may be showing it as long as it is open, whatever their title says; said once", arguments: untold)
    func neverTold(_ lines: [String], title: String) async throws {
        let room = try await Room()
        room.desk.windows.show(lines, title: title, in: Self.textEdit)
        await room.endDictation()
        #expect(await room.looksAtNothing())
        room.desk.windows.show(lines, title: "Senza titolo", in: Self.textEdit)
        #expect(await room.looksAtNothing())
        #expect(room.rig.events.told.count { $0 == Self.waits } == 1)
        room.desk.quit(Self.textEdit)
        #expect(await room.looksAgain())
    }

    @Test("An alert set after a dictation looks, if the text was seen to go; what was never found may be there", arguments: [true, false])
    func alertSetLater(isTold: Bool) async throws {
        let room = try await Room()
        let session = room.rig.session
        session.alerts.forEach { session.removeAlert($0.id) }
        room.desk.windows.show([isTold ? Self.dictated : "File"], in: Self.textEdit)
        await room.endDictation()
        #expect(await room.isRead())
        room.desk.windows.show(["Un altro documento"], in: Self.textEdit)
        #expect(await session.mayShowDictated() == !isTold)
    }

    @Test("Nor afterwards while the text is in a window, in front or not, as it was dictated or with some of it changed; said once", arguments: [
        ["La password della banca è rosa"], ["Prima riga", "LA PASSWORD DELLA  BANCA, è rosata. E altro"], ["Ho cambiato la password della banca ieri"],
    ])
    func after(_ lines: [String]) async throws {
        let room = try await Room()
        room.desk.windows.show(lines, in: Self.textEdit)
        await room.endDictation()
        #expect(await room.looksAtNothing())
        room.desk.front.withLock { $0 = FrontWindow(bundleID: AlertDesk.mail.bundleID, appName: AlertDesk.mail.name, frame: .zero) }
        #expect(await room.looksAtNothing())
        #expect(room.rig.events.told.count { $0 == Self.waits } == 1)
        room.desk.windows.show(["Prima riga"], in: Self.textEdit)
        #expect(await room.looksAgain())
    }

    @Test("An app that does not say what is in its windows may be showing it; one that was closed is not")
    func unreadable() async throws {
        let room = try await Room()
        room.desk.windows.show(nil, in: Self.textEdit)
        await room.endDictation()
        #expect(await room.looksAtNothing())
        room.desk.quit(Self.textEdit)
        #expect(await room.looksAgain())
    }

    /// Begins a dictation while the picture is being taken.
    private final class DictatingScreen: FakeCapturer, @unchecked Sendable {
        let begin = Locked<(@Sendable () -> Void)?>(nil)
        override func captureFrame(maxLongEdge: Int) async throws -> CapturedFrame {
            begin.current?()
            return try await super.captureFrame(maxLongEdge: maxLongEdge)
        }
    }

    @Test("Begun while the picture was being taken: that picture goes nowhere")
    func meanwhile() async throws {
        let desk = AlertDesk(), judge = FakeScreenJudge(false), screen = DictatingScreen(frame: PlannerSample.frame)
        let harness = Harness(
            mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(FakePlanner([.setAlert(Self.bar)]), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())),
            capturer: screen, wiring: desk.wiring(judge: judge), tuning: { timing in
                AlertDesk.quick(&timing)
                timing.dictationPollMs = 60_000
            }
        )
        let session = harness.session
        screen.begin.withLock {
            $0 = { [weak session] in session?.beginDictation(in: PlannerSample.snapshot(), field: nil, identity: nil, after: "", saying: "", startedListening: false) }
        }
        try harness.session.start(preparingVoice: false)
        await harness.run("avvisami quando la barra è piena")
        #expect(await eventually { screen.captures > 0 && harness.session.isDictating })
        for _ in 0..<3 { #expect(await desk.looksAgain(\.lockLooks)) }
        #expect(judge.questions.isEmpty && harness.session.alerts.count == 1)
        harness.session.stop()
    }
}
