// What an alert looks at, moved by the test: windows, open apps, the Downloads folder, the lock, a password field. Nothing of the Mac's own is read.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

extension EventLog {
    /// What was written beside the tasks, or with none.
    var told: [String] { all.compactMap { if case .aside(let text, done: true) = $0, !text.isEmpty { text } else { nil } } }
}

extension Harness {
    /// Something said that OnlySky answers with no turn: waits for its line.
    func ask(_ words: String) async {
        let before = events.told.count
        await session.handle(utterance: words)
        #expect(await eventually { events.told.count > before }, "\(words)")
    }
}

final class FakeAppWindows: AppWindowsReading, @unchecked Sendable {
    private let texts = Locked<[String: [AppWindowText]]>([:])
    private let readList = Locked<[String]>([])

    /// Every app read, in order.
    var reads: [String] { readList.current }

    /// One window of the app, with these lines under its title. Nil: the app does not answer.
    func show(_ lines: [String]?, title: String = "Finestra", in app: OpenApp) {
        texts.withLock { $0[app.bundleID] = lines.map { [AppWindowText(window: 1, page: nil, text: ([title] + $0).joined(separator: "\n"))] } }
    }

    func read(_ bundleID: String) async -> [AppWindowText]? {
        // Among the `reads` once what it answers is settled.
        defer { readList.withLock { $0.append(bundleID) } }
        return texts.current[bundleID]
    }
}

final class FakeScreenJudge: ScreenJudging, @unchecked Sendable {
    let answer: Locked<Bool?>
    private let asked = Locked<[String]>([])
    private let onAsk: (@Sendable () -> Void)?

    init(_ answer: Bool?, onAsk: (@Sendable () -> Void)? = nil) {
        self.answer = Locked(answer)
        self.onAsk = onAsk
    }

    var questions: [String] { asked.current }

    func isTrue(_ condition: String, on jpeg: Data) async -> Bool? {
        asked.withLock { $0.append(condition) }
        onAsk?()
        return answer.current
    }
}

/// A different picture at every look.
final class ChangingScreen: FakeCapturer, @unchecked Sendable {
    override func captureFrame(maxLongEdge: Int) async throws -> CapturedFrame {
        _ = try? await super.captureFrame(maxLongEdge: maxLongEdge)
        return CapturedFrame(jpeg: Data("\(captures)".utf8), pixelWidth: 1280, pixelHeight: 800, pointsPerPixel: 1, takenAt: Date(timeIntervalSince1970: 0))
    }
}

/// The Mac as the alerts see it.
final class AlertDesk: Sendable {
    static let terminal = OpenApp(name: "Terminale", bundleID: "com.apple.Terminal")
    static let mail = OpenApp(name: "Mail", bundleID: "com.apple.mail")
    static let passwords = OpenApp(name: "1Password", bundleID: "com.1password.1password")

    /// On the disk, open or not.
    let installed = [mail, passwords, OpenApp(name: "Zoom", bundleID: "us.zoom.xos")]
    let windows = FakeAppWindows()
    let apps = Locked([terminal, mail, passwords])
    /// How many times the open apps were looked at: once a round, while an alert needs them.
    let appLooks = Locked(0)
    let downloads = Locked<[String]?>(nil)
    let downloadLooks = Locked(0)
    /// macOS's own panel for the folder: nil, it has been answered long ago; else what the owner answers there, once `answered`.
    let downloadsAnswer = Locked<[String]??>(nil)
    let panels = Locked(0)
    let answered = Latch()
    let isLocked = Locked(false)
    /// How many times the lock was looked at: at every round.
    let lockLooks = Locked(0)
    let isTypingPassword = Locked(false)
    let front = Locked<FrontWindow?>(FrontWindow(bundleID: Sample.bundleID, appName: Sample.appName, frame: CGRect(x: 0, y: 0, width: 800, height: 600)))

    init() {
        windows.show(["Compilazione in corso"], in: Self.terminal)
        windows.show(["Posta in arrivo"], in: Self.mail)
    }

    func quit(_ app: OpenApp) { apps.withLock { $0.removeAll { $0 == app } } }
    func open(_ app: OpenApp) { apps.withLock { $0.append(app) } }

    /// Some more whole rounds of looks have gone by.
    func looksAgain(_ looks: KeyPath<AlertDesk, Locked<Int>> = \.appLooks) async -> Bool {
        let before = self[keyPath: looks].current
        return await eventually { self[keyPath: looks].current >= before + 6 }
    }

    var secureInput: SecureInputProbe { SecureInputProbe { [isTypingPassword] in isTypingPassword.current } }

    func wiring(judge: (any ScreenJudging)? = nil, more: (@Sendable (inout SessionDependencies) -> Void)? = nil) -> @Sendable (inout SessionDependencies) -> Void {
        { [self] deps in
            deps.keepsAlerts = true
            deps.appWindows = windows
            deps.openApps = { [apps, appLooks] in
                appLooks.withLock { $0 += 1 }
                return apps.current
            }
            deps.installedApp = { [installed] name in installed.first { $0.name.lowercased() == name.lowercased() } }
            deps.downloads = { [downloads, downloadLooks] in
                downloadLooks.withLock { $0 += 1 }
                return downloads.current
            }
            deps.downloadsAreUndecided = { [downloadsAnswer] in downloadsAnswer.current != nil }
            deps.askForDownloads = { [downloads, downloadsAnswer, panels, answered] in
                panels.withLock { $0 += 1 }
                await answered.wait()
                let answer = downloadsAnswer.withLock { answer in
                    defer { answer = nil }
                    return answer
                }
                downloads.withLock { $0 = answer ?? nil }
            }
            deps.screenIsLocked = { [isLocked, lockLooks] in
                lockLooks.withLock { $0 += 1 }
                return isLocked.current
            }
            deps.secureInput = secureInput
            deps.frontWindow = self
            deps.screenJudge = judge
            more?(&deps)
        }
    }

    /// The clock is the test's: the looks follow each other at once.
    static let quick: @Sendable (inout SessionTiming) -> Void = { timing in
        timing.alertPollMs = 2
        timing.alertPollMaxMs = 4
        timing.alertDuePollMs = 2
        timing.alertRestMs = 4
        // A line is written once: `AlertPresenceTests` has the others.
        timing.alertLineMs = .max / 1_000_000
    }
}

extension AlertDesk: FrontWindowLocating {
    func frontWindow() async -> FrontWindow? { front.current }
}
