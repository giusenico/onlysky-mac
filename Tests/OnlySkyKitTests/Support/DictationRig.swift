// What the tests of a dictation (`DictationModeTests`, `DictationCareTests`) work with: an app with one field, and a session that hears.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

/// An app with one field in front: what is typed goes in it, at its end.
final class DictationWriter: UIReading, FocusedFieldReading, @unchecked Sendable {
    struct Screen {
        var app = "TextEdit"
        var bundleID = "com.apple.TextEdit"
        var host: String?
        var role = "AXTextArea"
        var label = "Testo"
        var button = "Invia"
        var text = ""
        var secure = false
        var hasField = true
        var x = 10.0
        /// The app tells what stands before the cursor, and says which element it is.
        var tellsCursor = true
        var showsValue = true
        var title = "Documento"
        /// Nil: it goes with the place.
        var identity: Int?
        /// What the app makes of what was typed.
        var corrects: [String: String] = [:]
        /// What stands before the cursor once an arrow has moved it.
        var above: String?
        /// How many reads of the screen are still to fail.
        var failures = 0
    }

    struct CannotRead: Error {}

    let screen: Locked<Screen>
    let actor: FakeActor

    init(_ screen: Screen) {
        let screen = Locked(screen)
        self.screen = screen
        actor = FakeActor { action, _ in
            screen.withLock { screen in
                switch action {
                case .type(_, let text):
                    screen.text += text
                    for (wrong, right) in screen.corrects { screen.text = screen.text.replacingOccurrences(of: wrong, with: right) }
                case .key(let chord) where chord.key == "delete" && chord.modifiers.isEmpty: _ = screen.text.popLast()
                case .key(let chord) where chord.key == "return": screen.text += "\n"
                case .key(let chord) where chord.key == "up": screen.text = screen.above ?? screen.text
                default: break
                }
            }
            return .ok
        }
    }

    var text: String { screen.current.text }
    var keys: [String] { actor.performed.compactMap { if case .key(let chord) = $0 { (chord.modifiers.map(\.rawValue).sorted() + [chord.key]).joined(separator: "+") } else { nil } } }

    func snapshot(maxElements: Int) async throws -> UISnapshot {
        let fails = screen.withLock { screen in
            defer { screen.failures = max(0, screen.failures - 1) }
            return screen.failures > 0
        }
        if fails { throw CannotRead() }
        let now = screen.current
        var elements = [element(1, "AXButton", now.button, x: 700, y: 10, width: 80, height: 30)]
        if now.hasField {
            elements.append(element(
                2, now.role, now.label, x: now.x, y: 100, width: 300, height: 24, value: now.showsValue && !now.secure ? now.text : nil, focused: true, secure: now.secure
            ))
        }
        return UISnapshot(
            appName: now.app, bundleID: now.bundleID, windowTitle: now.title, elements: elements, takenAt: Date(timeIntervalSince1970: 1_000), pageHost: now.host
        )
    }

    func focusedField(of bundleID: String, maxCharacters: Int) async -> FocusedFieldRead {
        let now = screen.current
        guard now.tellsCursor, now.bundleID == bundleID, now.hasField else { return .unknown }
        return .field(FocusedField(identity: now.identity ?? Int(now.x), role: now.role, isSecure: now.secure, before: now.secure ? nil : now.text))
    }
}

struct DictationRig {
    let rig: ListeningRig
    let writer: DictationWriter
    let judge: FakeJudge

    var session: Session { rig.session }
    var isOn: Bool { session.isDictating }
    var shown: [String?] { rig.events.all.compactMap { if case .dictation(let words) = $0 { .some(words) } else { nil } } }

    static func make(
        _ texts: [String], in screen: DictationWriter.Screen = DictationWriter.Screen(), mode: ExecutionMode = .act, escalation: (any SessionEscalationHandling)? = nil, confirm: Bool = false,
        switchOn: Bool = true, secureInput: SecureInputProbe = SecureInputProbe { false }, isLocked: (@Sendable () -> Bool)? = nil, front: (any FrontWindowLocating)? = nil, pollMs: Int = 5, writer given: DictationWriter? = nil,
        excluding excluded: Set<String> = [], speaks: Bool = false, keepsAlerts: Bool = false, talkKeySays: String = "scorri giù"
    ) async throws -> DictationRig {
        let writer = given ?? DictationWriter(screen)
        let judge = FakeJudge([.forAssistant])
        let rig = try await ListeningRig.make(
            texts, judge: judge, mode: mode, actor: writer.actor, confirm: confirm, escalation: escalation, pushToTalkText: talkKeySays, switchOn: switchOn, spokenReplies: speaks,
            secureInput: secureInput, frontWindow: front, screenIsLocked: isLocked, wiring: {
                $0.ui = writer
                $0.keepsAlerts = keepsAlerts
                guard !excluded.isEmpty else { return }
                var policy = SafetyPolicy()
                policy.excludedBundleIDs.formUnion(excluded)
                $0.gate = SafetyGate(policy: policy)
            }, tuning: { ($0.dictationPollMs, $0.numbersPollMs) = (pollMs, 10) }
        )
        return DictationRig(rig: rig, writer: writer, judge: judge)
    }

    /// The first sentence is the order to begin.
    func begin(_ index: Int = 0) async {
        #expect(await rig.hearTurn(index))
        #expect(await eventually { isOn })
    }

    /// Heard, and written.
    func hear(_ indexes: Int...) async {
        for index in indexes { await rig.hear(index) }
        #expect(await written())
    }

    func written() async -> Bool {
        await eventually { session.shared.withLock { $0.dictation.map { !$0.hasWork && $0.writing == nil } ?? true } }
    }

    func isOver(_ why: DictationEnd) async -> Bool {
        let line = Messages.dictationEnded(why)
        return await eventually { !isOn && (line.map(rig.events.voiceNotices.contains) ?? true) }
    }
}
