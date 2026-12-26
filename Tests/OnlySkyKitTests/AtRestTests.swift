// What OnlySky does while nothing happens: it listens, and otherwise sleeps. Ten quiet minutes on a clock of the test's own, and a list of
// everything in the sources that waits or repeats: whoever adds to it says when it runs.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

/// The Mac of somebody who has gone for a coffee.
private struct QuietDesk {
    let time = QuietTime()
    let isOn = Locked(true)
    let isLocked = Locked(false)
    let hints = ScreenHints()
    /// How many times the window in front was asked for.
    let asks = Locked(0)
    let alerts = AlertDesk()

    struct Front: FrontWindowLocating {
        let asks: Locked<Int>
        func frontWindow() async -> FrontWindow? {
            asks.withLock { $0 += 1 }
            return FrontWindow(bundleID: PlannerSample.snapshot().bundleID, appName: "TextEdit", frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        }
    }

    func listen(_ texts: [String] = [], prewarm: (@Sendable () async -> Void)? = nil) async throws -> ListeningRig {
        let rig = try await ListeningRig.make(
            texts, mode: .act, reader: FakeReader(PlannerSample.snapshot()),
            escalation: testEscalation(FakePlanner([]), runner: testRunner(TestLauncher(), tasksRoot: makeTasksRoot())), clock: time.clock, spokenReplies: false,
            capturer: FakeCapturer(frame: PlannerSample.frame), plannerObservations: true, watchesScreen: true, screenIsOn: { isOn.current },
            wiring: alerts.wiring {
                $0.screenIsLocked = { isLocked.current }
                $0.screenMayHaveChanged = { hints.stream() }
                $0.frontWindow = Front(asks: asks)
                $0.prewarm = prewarm
            },
            tuning: { $0.rest = time.rest }
        )
        #expect(await eventually { rig.harness.reader.calls == 1 && time.sleepers == 1 })
        return rig
    }
}

@Suite("At rest")
struct AtRestTests {
    @Test("Ten quiet minutes with the microphone on: it wakes less than twice a minute, and nothing else is alive")
    func quiet() async throws {
        let desk = QuietDesk()
        let rig = try await desk.listen()
        let sleeps = rig.harness.sleeps.current.count
        #expect(await desk.time.pass(minutes: 10))
        #expect(desk.time.wakeUps <= 20, "\(desk.time.wakeUps) wake-ups in ten minutes with nobody at the Mac: what has been added?")
        #expect(rig.harness.reader.calls <= 21 && desk.asks.current <= 42)
        #expect(rig.harness.capturer.captures == 1, "a picture is for somebody who speaks, or for a new window")
        #expect(rig.harness.sleeps.current.count == sleeps)
        // A task that is always there is listed here, with what it waits for: an event, never the time.
        #expect(Holdings(rig.session.shared.withLock { $0 }).tasks == ["inputTask", "screenTask", "openMic.receiver", "openMic.partialReceiver"])
    }

    @Test("With the display off, or the Mac locked, it does not wake at all; it looks as soon as the screen is back", arguments: [true, false])
    func dark(isLocked: Bool) async throws {
        let desk = QuietDesk()
        let rig = try await desk.listen()
        if isLocked { desk.isLocked.withLock { $0 = true } } else { desk.isOn.withLock { $0 = false } }
        desk.hints.send()
        #expect(await eventually { desk.time.sleepers == 0 })
        let (looks, asks) = (rig.harness.reader.calls, desk.asks.current)
        #expect(await desk.time.pass(minutes: 600))
        #expect(desk.time.wakeUps == 0 && rig.harness.reader.calls == looks && desk.asks.current == asks)
        desk.isLocked.withLock { $0 = false }
        desk.isOn.withLock { $0 = true }
        desk.hints.send()
        #expect(await eventually { rig.harness.reader.calls == looks + 1 })
    }

    @Test("The first word after an empty room makes it look at once, and the first key too", arguments: [true, false])
    func somebodyIsBack(bySpeech: Bool) async throws {
        let desk = QuietDesk()
        let rig = try await desk.listen()
        #expect(await desk.time.pass(minutes: 10.2))
        let looks = rig.harness.reader.calls
        if bySpeech { rig.listener.sayPartial("allora", segment: 1) } else { rig.harness.input.send(.userActivity) }
        #expect(await eventually { rig.harness.reader.calls == looks + 1 })
    }

    /// The clock is the test's: what is there without it moving is there at the first word.
    @Test("The first sentence after ten quiet minutes finds what one in a conversation finds: a look of this moment with its picture, and the connection", arguments: [0.1, 10.2])
    func asReady(minutes: Double) async throws {
        let desk = QuietDesk()
        let connections = Locked(0)
        let rig = try await desk.listen(prewarm: { connections.withLock { $0 += 1 } })
        #expect(await desk.time.pass(minutes: minutes))
        let looks = rig.harness.reader.calls
        rig.listener.sayPartial("cerca un regalo", segment: 1)
        #expect(await eventually { rig.harness.capturer.captures == 2 && connections.current == 1 })
        #expect(rig.harness.reader.calls == looks + 1)
        #expect(await eventually { rig.session.shared.withLock { $0.openMic.watch?.seen?.look.frame } != nil })
        #expect(await rig.session.readyLook()?.readAt == desk.time.clock.current)
    }

    @Test("A reminder for tomorrow is looked at once a minute, no more; and it is not late")
    func reminder() async throws {
        let desk = QuietDesk()
        let rig = try await desk.listen()
        await rig.harness.ask("timer di dodici minuti")
        #expect(rig.session.alerts.count == 1)
        #expect(await eventually { desk.time.sleepers == 2 })
        let before = desk.time.wakeUps
        #expect(await desk.time.pass(minutes: 10))
        #expect(desk.time.wakeUps - before <= 32)
        #expect(await desk.time.pass(minutes: 1.99) && rig.session.alerts.count == 1)
        desk.time.pass(ms: 700)
        #expect(await eventually { rig.events.told.last == "Timer di 12 minuti finito." })
    }

    @Test("A line that nobody can read on a locked Mac waits without being looked at, and is there when it is unlocked")
    func unread() async throws {
        let desk = QuietDesk()
        let rig = try await desk.listen()
        await rig.harness.ask("timer di due minuti")
        #expect(await eventually { desk.time.sleepers == 2 })
        desk.isLocked.withLock { $0 = true }
        desk.hints.send()
        #expect(await eventually { desk.time.sleepers == 1 })
        #expect(await desk.time.pass(minutes: 3))
        #expect(await eventually { rig.session.alerts.isEmpty && desk.time.sleepers == 1 })
        let before = desk.time.wakeUps
        #expect(await desk.time.pass(minutes: 10))
        #expect(desk.time.wakeUps - before <= 11 && rig.events.told.last != "Timer di 2 minuti finito.")
        desk.isLocked.withLock { $0 = false }
        desk.hints.send()
        #expect(await eventually { rig.events.told.last == "Timer di 2 minuti finito." })
    }

    /// The files that wait or repeat, and when: `atRest`, or only while something is in use.
    private static let known: [String: String] = [
        // At rest.
        "SessionDependencies.swift": "at rest: what `sleep` and `rest` are; the looks at the screen (8 s, a minute with nobody there) and the alerts",
        "VADContinuousListener.swift": "at rest: a counter, every 500 ms while the microphone is open (a capture that dies says nothing)",
        "EventTapMonitor.swift": "at rest: the talk key's tap, every 5 s, a minute in the dark (macOS switches it off without a word)",
        "CLIRuntime.swift": "the command line: once an hour, keeps the run loop",
        // In use.
        "TurnWatchdog.swift": "a turn", "TurnRun+Confirmation.swift": "an approval", "TurnRun+Pointer.swift": "a turn, once", "TurnRun+Guidance.swift": "Guida",
        "Session+Numbers.swift": "the numbers are up", "Session+Ring.swift": "it rings", "Session+Drawings.swift": "something is drawn",
        "Session+ReadAloud.swift": "it reads aloud and something rings",
        "Session+Board.swift": "the board is open", "Session+DictationMode.swift": "a dictation", "Session+DownloadsFolder.swift": "macOS asks for the folder",
        "Session+Preferences.swift": "a question waits for a turn to end", "Session+Help.swift": "once, for the list", "VoiceCapture.swift": "once, at the talk key",
        "Session+Speaker.swift": "for a minute after a voice", "Session+Recogniser.swift": "the recogniser is broken",
        "Session+ContinuousListening.swift": "the microphone is gone, or just back", "AppComposition.swift": "once, after typing",
        "Scheduling.swift": "the app's one-shot timers, and the permissions while their window is open", "BarWindowController.swift": "the bar changes size",
        "BoardView.swift": "the board moves", "SkyOrb.swift": "it hears or thinks, and the window can be seen", "ApprovalView.swift": "an approval, every second",
        "ClickRippleView.swift": "a click", "StatusItemController.swift": "the panel under the icon is open, every second",
        "MenuPanelView.swift": "that panel is open, and OnlySky listens", "SafetyGate.swift": "a request", "AddresseeJudge.swift": "a request", "ClaudeClient.swift": "a request",
        "BoardDrafter.swift": "a request", "ComputerUsePlanner.swift": "a request", "PlannerTypes.swift": "a request", "PlannerBatch.swift": "a request",
        "ConversationResponder.swift": "a request", "TextEditor.swift": "a request", "TimeLimit.swift": "a call that may hang",
        "ClaudeCodeRunner.swift": "a background task", "SystemProcessLauncher.swift": "a background task", "FrameSettler.swift": "after an action",
        "WindowTextReader.swift": "a reading", "SystemActor.swift": "an action", "SystemSpeaker.swift": "it speaks", "KokoroSpeaker.swift": "it speaks",
        "RollingTranscriber.swift": "a sentence", "BlendedTranscriber.swift": "a sentence",
    ]

    @Test("Everything in the sources that waits or repeats is known")
    func known() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let waits = [
            "Task.sleep(", "asyncAfter(", "makeTimerSource(", "Timer(timeInterval", "scheduledTimer(", "Timer.publish(", "TimelineView(", "displayLink(",
            "CADisplayLink(", "CVDisplayLink", "repeatForever", "Clock().sleep(", "Thread.sleep", "usleep(",
        ]
        let packages = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Packages").path).map { "Packages/\($0)/Sources" }
        var found: Set<String> = []
        for folder in ["Sources"] + packages {
            let files = FileManager.default.enumerator(at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil)
            while let file = files?.nextObject() as? URL {
                guard file.pathExtension == "swift", let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
                let code = text.split(separator: "\n").filter { !$0.drop { $0 == " " }.hasPrefix("//") }
                if code.contains(where: { line in waits.contains { line.contains($0) } }) { found.insert(file.lastPathComponent) }
            }
        }
        #expect(found.count > 20)
        #expect(found.subtracting(Self.known.keys).sorted() == [], "these wait or repeat: say here when, and whether they do with nobody at the Mac")
        #expect(Set(Self.known.keys).subtracting(found).sorted() == [], "these no longer do")
    }
}
