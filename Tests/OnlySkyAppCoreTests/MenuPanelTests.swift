// The panel under the icon: what its sky says, the one control that goes with it, its rows, and where it opens.
import AppKit
import OnlySkyContract
import OnlySkyKit
import SwiftUI
import Testing
@testable import OnlySkyAppCore

private func snapshot(_ change: (inout MenuSnapshot) -> Void = { _ in }) -> MenuSnapshot {
    var snapshot = MenuSnapshot()
    (snapshot.listening, snapshot.voice) = (true, .ready)
    change(&snapshot)
    return snapshot
}

@Suite("The panel's head")
struct MenuHeadTests {
    @Test("At rest: ready, with the talk key and the switch off; listening, with the switch on")
    func rest() {
        let ready = MenuHead(snapshot())
        #expect(ready.title == "Pronto" && ready.detail == "Tieni premuto ⌥ destro e parla")
        #expect(ready.control == .listening(isOn: false) && ready.glyph == .cloud)
        #expect(MenuHead(snapshot { $0.talkKey = .rightControl }).detail == "Tieni premuto ⌃ destro e parla")
        let listening = MenuHead(snapshot { ($0.continuousListening, $0.continuousListeningActive) = (true, true) })
        #expect(listening.title == "Ti ascolto" && listening.control == .listening(isOn: true) && listening.glyph == .wave)
        // Asked for, not yet there: it does not say it listens.
        let starting = MenuHead(snapshot { $0.continuousListening = true })
        #expect(starting.title == "Un attimo" && starting.control == .listening(isOn: true) && starting.glyph != .wave)
        let voice = MenuHead(snapshot { $0.voice = .preparing })
        #expect(voice.detail == "Voce in preparazione…" && voice.control == .listening(isOn: false))
    }

    @Test("While anything runs the control stops it, whatever is missing", arguments: [SessionState.listening, .thinking, .acting, .awaitingConfirmation, .background])
    func stops(_ state: SessionState) {
        let missing: [(inout MenuSnapshot) -> Void] = [
            { _ in }, { $0.keyPresent = false }, { $0.startError = "Il microfono non risponde" }, { $0.listening = false }, { $0.voice = .failed("rete") },
            { ($0.continuousListening, $0.continuousListeningActive) = (true, true) },
        ]
        for change in missing {
            #expect(MenuHead(snapshot { change(&$0); $0.state = state }).control == .stop)
        }
        #expect(MenuPanelCommand.stop.action == .stop && !MenuPanelCommand.stop.closesPanel)
    }

    @Test("It says when it still listens while it works, and how to stop it from anywhere")
    func working() {
        #expect(MenuHead(snapshot { ($0.state, $0.continuousListening, $0.continuousListeningActive) = (.acting, true, true) }).detail == "Ti ascolto anche adesso")
        #expect(MenuHead(snapshot { $0.state = .acting }).detail == "Esc Esc ferma tutto")
        #expect(MenuHead(snapshot { $0.state = .awaitingConfirmation }).hour == .sunset)
    }

    @Test("What is missing has its own button, the most pressing first")
    func needs() {
        func need(_ change: (inout MenuSnapshot) -> Void) -> MenuNeed? { MenuNeed(snapshot(change)) }
        #expect(need { _ in } == nil && need { $0.voice = .preparing } == nil)
        #expect(need { ($0.startError, $0.listening, $0.keyPresent) = ("Il microfono non risponde", false, false) } == .startError("Il microfono non risponde"))
        #expect(need { ($0.listening, $0.keyPresent) = (false, false) } == .talkKey)
        #expect(need { ($0.keyPresent, $0.voice) = (false, .notPrepared) } == .apiKey)
        #expect(need { $0.voice = .notPrepared } == .voiceDownload)
        #expect(need { $0.voice = .failed("rete") } == .voiceFailed)
        let head = MenuHead(snapshot { $0.keyPresent = false })
        #expect(head.title == "Manca la chiave" && head.hour == .sunset && head.control == .need(.apiKey))
        #expect(MenuNeed.apiKey.button == "Aggiungi" && MenuPanelCommand.need(.apiKey).action == .apiKey)
        #expect(MenuPanelCommand.need(.talkKey).action == .onboarding)
        // What the system says goes through the same cleaning as everything from outside.
        #expect(MenuNeed.startError("a\u{202E}b\nc").detail == "ab⏎c")
        #expect(MenuNeed.startError(String(repeating: "e", count: 300)).detail.count <= 91)
    }
}

@Suite("The panel's rows")
struct MenuRowTests {
    static let now = Date(timeIntervalSince1970: 1_000_000)

    @Test("The tasks, then the alerts, each with its time and its way out")
    func rows() {
        let task = UUID()
        let rows = MenuRow.all(snapshot {
            $0.tasks = [BackgroundTaskSummary(id: task, text: "Cerco tre\u{202E} ricette", startedAt: Self.now - 250)]
            $0.alerts = [AlertSummary(id: 7, text: "Fra dieci minuti: la pasta", date: Self.now + 330), AlertSummary(id: 8, text: "Quando finisce il download")]
        }, now: Self.now)
        #expect(rows.map(\.text) == ["Cerco tre ricette", "Fra dieci minuti: la pasta", "Quando finisce il download"])
        #expect(rows.map(\.detail) == ["da 4 minuti", "fra 6 minuti", nil])
        #expect(rows.map(\.id) == [.task(task), .alert(7), .alert(8)])
        #expect(rows.map(\.removal) == ["Ferma questo compito", "Togli questo avviso", "Togli questo avviso"])
    }

    @Test("How long ago", arguments: [(0.0, "appena iniziato"), (59, "appena iniziato"), (60, "da un minuto"), (125, "da 2 minuti"), (3600, "da più di un'ora"), (-5, "appena iniziato")])
    func since(_ ago: TimeInterval, _ words: String) {
        #expect(MenuRow.since(Self.now - ago, now: Self.now) == words)
    }

    @Test("In how long", arguments: [
        (-3.0, "adesso"), (0, "adesso"), (1, "fra meno di un minuto"), (60, "fra meno di un minuto"), (61, "fra 2 minuti"), (3600, "fra un'ora"), (7500, "fra 2 ore e 5 min"),
        (3 * 86400, nil),
    ] as [(TimeInterval, String?)])
    func until(_ ahead: TimeInterval, _ words: String?) {
        #expect(MenuRow.until(Self.now + ahead, now: Self.now) == words)
    }

    @Test("The minutes go by while it is open, and nothing is drawn again when no word changes")
    @MainActor
    func ticks() {
        let model = MenuPanelModel()
        model.update(snapshot { $0.tasks = [BackgroundTaskSummary(id: UUID(), text: "Ricette", startedAt: Self.now)] }, now: Self.now)
        var drawn = 0
        let watching = model.objectWillChange.sink { drawn += 1 }
        for second in 1..<60 { model.tick(now: Self.now + Double(second)) }
        #expect(drawn == 0)
        model.tick(now: Self.now + 60)
        #expect(drawn == 1 && model.rows.first?.detail == "da un minuto")
        withExtendedLifetime(watching) {}
    }

    @Test("«⋯» is closed again every time the panel opens")
    @MainActor
    func more() {
        let model = MenuPanelModel()
        model.opened()
        model.showsMore = true
        model.closed()
        #expect(!model.isOpen)
        model.opened()
        #expect(model.isOpen && !model.showsMore)
    }
}

@Suite("The panel's place")
struct MenuPanelPlaceTests {
    static let screen = CGRect(x: 0, y: 0, width: 1440, height: 868)

    @Test("Under the icon, centred on it, inside the screen")
    func place() {
        let size = CGSize(width: 348, height: 500)
        let frame = MenuPanelGeometry.frame(size: size, under: CGRect(x: 900, y: 872, width: 30, height: 24), in: Self.screen)
        #expect(frame.midX == 915 && frame.maxY == 862 && frame.size == size)
        let right = MenuPanelGeometry.frame(size: size, under: CGRect(x: 1400, y: 872, width: 30, height: 24), in: Self.screen)
        #expect(right.maxX == 1432)
        let left = MenuPanelGeometry.frame(size: size, under: CGRect(x: 4, y: 872, width: 30, height: 24), in: Self.screen)
        #expect(left.minX == 8)
        // Another screen, to the left of the main one.
        let other = MenuPanelGeometry.frame(size: size, under: CGRect(x: -200, y: 872, width: 30, height: 24), in: Self.screen.offsetBy(dx: -1440, dy: 0))
        #expect(other.maxX <= -8 && other.minX >= -1432)
    }

    @Test("Never taller than the screen; its top stays")
    func tall() {
        let frame = MenuPanelGeometry.frame(size: CGSize(width: 348, height: 2000), under: CGRect(x: 900, y: 872, width: 30, height: 24), in: Self.screen)
        #expect(frame.maxY == 862 && frame.minY == 8)
    }

    @Test("The click that closed it does not open it again; the next one does")
    func toggle() {
        #expect(MenuPanelToggle.opens(isOpen: false, closedElsewhereAt: nil, now: 10))
        #expect(!MenuPanelToggle.opens(isOpen: true, closedElsewhereAt: nil, now: 10))
        #expect(!MenuPanelToggle.opens(isOpen: true, closedElsewhereAt: 1, now: 10))
        #expect(!MenuPanelToggle.opens(isOpen: false, closedElsewhereAt: 10, now: 10.1))
        #expect(MenuPanelToggle.opens(isOpen: false, closedElsewhereAt: 10, now: 10.5))
    }
}

@Suite("A press on what has just moved")
@MainActor
struct MenuPanelPressTests {
    static let now = MenuRowTests.now

    private func model(_ change: (inout MenuSnapshot) -> Void) -> MenuPanelModel {
        let model = MenuPanelModel()
        model.update(snapshot(change), now: Self.now)
        model.opened()
        return model
    }

    @Test("The second press of a double click is no command, wherever it lands; «Ferma» always is")
    func double() {
        let model = model { $0.state = .acting }
        for command in [.continuousListening, .onlyOwner, .mode(.act), .removeAlert(2), .help, .quit] as [MenuPanelCommand] {
            #expect(model.isMeant(command, clickCount: 1, now: Self.now) && !model.isMeant(command, clickCount: 2, now: Self.now), "\(command)")
        }
        #expect(model.isMeant(.stop, clickCount: 2, now: Self.now))
    }

    @Test("What takes another thing's place is not pressed for half a second")
    func moved() {
        let alerts = [AlertSummary(id: 1, text: "Uno"), AlertSummary(id: 2, text: "Due")]
        let changes: [(String, (inout MenuSnapshot) -> Void)] = [
            ("the task ended, and the switch is where «Ferma» was", { $0.state = .idle }),
            ("an alert went", { $0.alerts = [alerts[1]] }),
            ("the last ones went", { $0.alerts = [] }),
            ("a reply came", { $0.lastReply = "Fatto." }),
            ("«solo me» was taken away by voice", { $0.ownerVoice.onlyOwner = false }),
            ("the month's warning came", { $0.spend = SpendPresentation(MonthlySpend(month: "2026-12", spentUSD: 86, capUSD: 100, unreadable: nil)) }),
        ]
        for (name, change) in changes {
            let start: (inout MenuSnapshot) -> Void = {
                $0.state = .acting
                $0.alerts = alerts
                $0.ownerVoice = OwnerVoiceState(isModelOnDisk: true, isVoiceLearned: true, onlyOwner: true)
                $0.spend = SpendPresentation(MonthlySpend(month: "2026-12", spentUSD: 12, capUSD: 100, unreadable: nil))
            }
            let model = model(start)
            #expect(model.isMeant(.onlyOwner, clickCount: 1, now: Self.now), "\(name)")
            model.update(snapshot { start(&$0); change(&$0) }, now: Self.now)
            #expect(!model.isMeant(.onlyOwner, clickCount: 1, now: Self.now.addingTimeInterval(0.3)), "\(name)")
            #expect(model.isMeant(.stop, clickCount: 1, now: Self.now.addingTimeInterval(0.3)), "\(name)")
            #expect(model.isMeant(.onlyOwner, clickCount: 1, now: Self.now.addingTimeInterval(0.6)), "\(name)")
        }
    }

    @Test("What only changes its words moves nothing, nor does what changed before it was opened")
    func still() {
        let model = model { $0.tasks = [BackgroundTaskSummary(id: UUID(), text: "Ricette", startedAt: Self.now)] }
        #expect(model.isMeant(.help, clickCount: 1, now: Self.now))
        model.tick(now: Self.now.addingTimeInterval(120))
        #expect(model.isMeant(.help, clickCount: 1, now: Self.now.addingTimeInterval(120)))
    }
}

@Suite("The panel, out of the way")
struct MenuPanelAwayTests {
    @Test("A request that starts takes the panel away, unless something is being written; one already running when it was opened does not")
    func starts() {
        for from in [SessionState.idle, .listening, .background] {
            for to in [SessionState.thinking, .acting] {
                #expect(MenuPanelToggle.leaves(from: from, to: to, isWriting: false), "\(from) \(to)")
                #expect(!MenuPanelToggle.leaves(from: from, to: to, isWriting: true), "\(from) \(to)")
            }
        }
        for (from, to) in [
            (SessionState.acting, SessionState.thinking), (.thinking, .acting), (.awaitingConfirmation, .acting), (.idle, .listening), (.idle, .background),
            (.acting, .idle), (.idle, .awaitingConfirmation),
        ] {
            #expect(!MenuPanelToggle.leaves(from: from, to: to, isWriting: false), "\(from) \(to)")
        }
    }
}

@Suite("The panel, drawn")
@MainActor
struct MenuPanelDrawnTests {
    private func height(_ snapshot: MenuSnapshot, more: Bool = false) -> CGFloat {
        let model = MenuPanelModel()
        model.update(snapshot, now: MenuRowTests.now)
        model.showsMore = more
        let field = CommandFieldView(model: CommandFieldModel(scheduler: ManualScheduler(), ownPID: 1), isBare: true)
        let host = NSHostingView(rootView: MenuPanelView(model: model, field: field).frame(maxHeight: .infinity, alignment: .top))
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.width == MenuPanelGeometry.width)
        return host.fittingSize.height
    }

    @Test("Full of things, it still fits the smallest MacBook's screen")
    func fits() {
        let full = snapshot {
            $0.state = .background
            $0.typeShortcut = .default
            $0.lastReply = String(repeating: "Domani piove fino alle tre. ", count: 20)
            $0.ownerVoice = OwnerVoiceState(isModelOnDisk: true, isVoiceLearned: true, onlyOwner: true)
            $0.spend = SpendPresentation(MonthlySpend(month: "2026-12", spentUSD: 100, capUSD: 100, unreadable: nil))
            $0.alerts = (0..<12).map { AlertSummary(id: $0, text: String(repeating: "avviso lungo ", count: 8), date: MenuRowTests.now + 600) }
        }
        let tall = height(full, more: true)
        #expect(tall <= 832, "\(tall)")
        #expect(height(snapshot()) < height(full))
    }

    @Test("Every press goes out as its command: only that way does it reach the app")
    func commands() {
        let id = UUID()
        let all: [(MenuPanelCommand, StatusMenuAction, Bool)] = [
            (.stop, .stop, false), (.continuousListening, .continuousListening, false), (.onlyOwner, .onlyOwner, false), (.board, .board, true),
            (.help, .help, true), (.lastReply, .lastReply, true), (.settings, .settings, true), (.permissions, .onboarding, true), (.journal, .journal, true),
            (.quit, .quit, true), (.need(.apiKey), .apiKey, true), (.need(.voiceFailed), .onboarding, true), (.mode(.act), .chooseAct, false),
            (.mode(.dryRun), .chooseDryRun, false), (.stopTask(id), .stopTask, false), (.removeAlert(1), .removeAlert, false), (.removeAllAlerts, .removeAlert, false),
        ]
        for (command, action, closes) in all { #expect(command.action == action && command.closesPanel == closes, "\(command)") }
        // Only these need no readable event behind them: they show something and change nothing.
        #expect(Set(all.map(\.1).filter { $0.sensitivity == .standard }) == [.help, .lastReply, .onboarding, .journal])
    }
}

@Suite("The panel's buttons")
@MainActor
struct MenuPanelButtonTests {
    /// The panel in a window that is never on screen, and its buttons as VoiceOver finds them.
    @MainActor
    private final class Stage {
        let model = MenuPanelModel()
        let host: NSHostingView<AnyView>
        let window: NSWindow
        var heard: [MenuPanelCommand] = []

        init(_ snapshot: MenuSnapshot) {
            _ = NSApplication.shared
            let field = CommandFieldView(model: CommandFieldModel(scheduler: ManualScheduler(), ownPID: 1), isBare: true)
            model.update(snapshot, now: MenuRowTests.now)
            model.opened()
            model.showsMore = true
            host = NSHostingView(rootView: AnyView(MenuPanelView(model: model, field: field)))
            window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            model.perform = { [weak self] in self?.heard.append($0) }
        }

        /// SwiftUI's own elements answer to these names, and are no `NSAccessibilityProtocol`.
        func buttons() -> [NSObject] {
            var found: [NSObject] = [], left: [Any] = [host]
            while let next = left.popLast() {
                guard let element = next as? NSObject else { continue }
                if let role = element.ask("accessibilityRole") as? String, ["AXButton", "AXCheckBox", "AXRadioButton"].contains(role) { found.append(element) }
                left += element.ask("accessibilityChildren") as? [Any] ?? []
            }
            return found
        }
    }

    @Test("Each one asks for its own thing, all have a name, and none is missing")
    func all() {
        let task = UUID()
        let stage = Stage(snapshot {
            $0.state = .acting
            $0.typeShortcut = .default
            $0.lastReply = "Domani piove."
            $0.ownerVoice = OwnerVoiceState(isModelOnDisk: true, isVoiceLearned: true, onlyOwner: true)
            $0.spend = SpendPresentation(MonthlySpend(month: "2026-12", spentUSD: 12, capUSD: 100, unreadable: nil))
            $0.tasks = [BackgroundTaskSummary(id: task, text: "Ricette", startedAt: MenuRowTests.now)]
            $0.alerts = [AlertSummary(id: 1, text: "Uno"), AlertSummary(id: 2, text: "Due")]
        })
        // As VoiceOver does: until something asks for them, SwiftUI has no elements to give.
        let set = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        if NSApp.responds(to: set) { _ = NSApp.perform(set, with: true as NSNumber, with: "AXEnhancedUserInterface") }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        stage.host.layoutSubtreeIfNeeded()
        let buttons = stage.buttons(), names = buttons.map { $0.ask("accessibilityLabel") as? String ?? "" }
        #expect(!names.contains(""))
        for (button, name) in zip(buttons, names) where name != StatusMenuLabels.more { _ = button.perform(NSSelectorFromString("accessibilityPerformPress")) }
        let wanted: [MenuPanelCommand] = [
            .stop, .mode(.dryRun), .mode(.act), .stopTask(task), .removeAlert(1), .removeAlert(2), .removeAllAlerts, .lastReply, .board, .help, .onlyOwner, .settings,
            .permissions, .journal, .quit,
        ]
        for command in wanted { #expect(stage.heard.count { $0 == command } == 1, "\(command)") }
        #expect(stage.heard.count == wanted.count, "\(stage.heard)")
    }
}

private extension NSObject {
    func ask(_ name: String) -> Any? {
        let selector = NSSelectorFromString(name)
        return responds(to: selector) ? perform(selector)?.takeUnretainedValue() : nil
    }
}
