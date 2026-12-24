// OnlySkyKit — the accessibility text sent beside the planner's first screenshot (`PlannerObservation.screenText`):
// the app, the window and what the element table says, so a question about the screen is answered from text the
// model can read exactly. Screen content: Models frames it as untrusted data and bounds it again. Coordinates are
// left out (the planner's are pixels of the screenshot, the table's are points); a secure field's value never
// appears; only the table of an app that may be captured gets here (`SessionPlannerHost.initialObservation`).
// The other apps open (names only, never an excluded one) come with it: the picture shows only what nothing covers, and
// «torna su Firefox» or «che browser vedi?» are about more than that.
import Foundation
import OnlySkyContract

enum ObservationText {
    /// The whole text is at most this long (Models clips it to 4000 again).
    static let maxLength = 4_000
    /// A label or a value: at most this many characters.
    static let maxItemLength = 200
    /// Open apps named: at most this many, each at most `maxAppNameLength` characters.
    static let maxOpenApps = 25
    static let maxAppNameLength = 40

    /// One line for the app and window, one for the other apps open, then one per element with a label or a value; nil when
    /// nothing is readable.
    static func render(_ table: UISnapshot, front: WindowInFront = .unknown, openApps: [String] = []) -> String? {
        var lines: [String] = []
        let app = TurnMemory.clip(table.appName, maxItemLength)
        let window = table.windowTitle.map { TurnMemory.clip($0, maxItemLength) } ?? ""
        if !app.isEmpty || !window.isEmpty {
            let place = front == .noWindow
                ? tr(" — nessuna finestra aperta: sullo schermo si vedono le altre app", " — no window open: the screen shows the other apps")
                : window.isEmpty ? "" : tr(" — finestra: «\(window)»", " — window: “\(window)”")
            lines.append(tr("App: «\(app)»", "App: “\(app)”") + place)
        }
        var seen: Set<String> = [app]
        let others = openApps.map { TurnMemory.clip($0, maxAppNameLength) }.filter { !$0.isEmpty && seen.insert($0).inserted }
        if !others.isEmpty {
            lines.append(tr("Altre app aperte: ", "Other apps open: ")
                + others.prefix(maxOpenApps).map { tr("«\($0)»", "“\($0)”") }.joined(separator: ", "))
        }
        for element in table.elements {
            let label = TurnMemory.clip(element.label, maxItemLength)
            let value = element.secure ? "" : TurnMemory.clip(element.value ?? "", maxItemLength)
            guard !label.isEmpty || !value.isEmpty else { continue }
            var line = "- \(ClickTarget.roleName(element.role))"
            if !label.isEmpty { line += tr(" «\(label)»", " “\(label)”") }
            if !value.isEmpty { line += tr(": «\(value)»", ": “\(value)”") }
            if !element.enabled { line += tr(" (disattivato)", " (disabled)") }
            if element.focused { line += tr(" (attivo)", " (active)") }
            lines.append(line)
        }
        guard !lines.isEmpty else { return nil }
        var text = ""
        for line in lines {
            let next = text.isEmpty ? line : text + "\n" + line
            guard next.count <= maxLength else { break }
            text = next
        }
        return text.isEmpty ? nil : text
    }
}
