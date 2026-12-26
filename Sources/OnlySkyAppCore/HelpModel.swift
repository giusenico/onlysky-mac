// OnlySkyAppCore — the list of «cosa posso dire?» while it is on the screen: which page, and for how long. Kit says when it opens, turns and goes
// (`SessionEvent.help`); a click on it turns the page too, one anywhere else takes it away.
//
// As an `OverlayClearance` member it goes when Kit is about to hit-test a point under it.
import Combine
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit

/// Whether the list is up: Kit asks, from its own tasks, before it takes «avanti» to be for it.
public final class HelpOnScreen: @unchecked Sendable {
    private let lock = NSLock()
    private var up = false

    func set(_ up: Bool) { lock.withLock { self.up = up } }

    public var isUp: Bool { lock.withLock { up } }
}

@MainActor
public final class HelpModel: ObservableObject, HitTestClearing {
    /// It goes after this long without a word or a new page.
    public nonisolated static let quietTime: TimeInterval = 60
    /// The click that chose it in the menu may still be on its way.
    nonisolated static let settlingTime: TimeInterval = 0.5

    @Published public private(set) var page: HelpPage?
    /// All of those it goes through.
    public private(set) var pages: [HelpPage] = []
    public let onScreen = HelpOnScreen()

    /// Its window's place while it is up, in top-left points, and whether the pointer is on it.
    public var windowFrame: () -> CGRect? = { nil }
    public var pointerIsOver: () -> Bool = { false }
    /// The bar's.
    public var textSize: () -> BarTextSize = { .standard }
    /// VoiceOver reads each page.
    public var onAnnounce: ((String) -> Void)?

    private let scheduler: Scheduling
    private var openedAt = Date.distantPast
    private var quiet: ScheduledWork?

    public init(scheduler: Scheduling) {
        self.scheduler = scheduler
    }

    public func apply(_ event: SessionEvent) {
        switch event {
        case .help(.open(let scene)): open(scene)
        case .help(.turn): turn()
        case .help(.close): close()
        case .help(.ownerActs):
            if !pointerIsOver(), scheduler.now.timeIntervalSince(openedAt) > Self.settlingTime { close() }
        // Somebody speaks: they may be trying one.
        case .partial, .ignoredSpeech: if page != nil { startQuietTimer() }
        default: break
        }
    }

    public func open(_ scene: HelpScene) {
        pages = HelpPages.pages(for: scene, size: textSize())
        openedAt = scheduler.now
        show(pages.first)
    }

    /// The next one; after the last, the first.
    public func turn() {
        guard let page, !pages.isEmpty else { return }
        show(pages[page.number % pages.count])
    }

    public func close() { show(nil) }

    public func clear(boxes: [CGRect]) {
        if let frame = windowFrame(), OverlayClearance.mustOrderOut(windowFrame: frame, boxes: boxes) { close() }
    }

    /// The same page in the other language.
    public func languageChanged() {
        if let page { self.page = page }
    }

    private func show(_ next: HelpPage?) {
        onScreen.set(next != nil)
        quiet?.cancel()
        if next != nil { startQuietTimer() }
        if next != page { page = next }
        if let next { onAnnounce?(next.spoken) }
    }

    private func startQuietTimer() {
        quiet?.cancel()
        quiet = scheduler.schedule(after: Self.quietTime) { [weak self] in self?.close() }
    }
}

public enum HelpTexts {
    public static var menuHint: String { tr("Le frasi da dire a OnlySky", "What to say to OnlySky") }
    /// The list's own name.
    public static var title: String { tr("Cosa puoi dire", "What you can say") }
    /// VoiceOver's name for turning the page.
    static var next: String { tr("Pagina seguente", "Next page") }
    /// Under the sentences.
    static func foot(_ page: HelpPage) -> String {
        page.count == 1
            ? tr("Di' «chiudi» quando hai finito", "Say “close” when you’re done")
            : tr("Di' «avanti» per le altre, «chiudi» quando hai finito", "Say “next” for more, “close” when you’re done")
    }
    static func number(_ page: HelpPage) -> String { tr("\(page.number) di \(page.count)", "\(page.number) of \(page.count)") }
}
