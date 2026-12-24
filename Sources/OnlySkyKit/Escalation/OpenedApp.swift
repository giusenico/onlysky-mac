// OnlySkyKit — the planner's `open_app`: `.open(app:)` runs like the instant
// «apri …» (limits, gate, the platform's `AppResolver` over the installed and running apps by file name,
// localized display name and running name, journal), plus what a run that spans apps needs:
// - an excluded app named by the planner is refused before anything runs (by its known names, `excluded`);
// - the step is `ok` only once the requested app is in front, read on the element table every
//   `refocusPollMs` for at most `settleTimeoutMs`; otherwise it fails with a readable reason and the run
//   goes on (the planner may try another name or way);
// - an excluded app that comes to the front instead (another name, an app opening another) ends the turn; OnlySky's own window
//   is waited for (`OwnWindow`);
// - once it is in front, what the model saw belonged to the app it left: the screenshot reference, the
//   model's table and the typed run are cleared, and the next input reads a fresh table. The planner's next
//   screenshot sets the new reference.
//
// Kit cannot see the platform's choice of app (`ActionOutcome` carries none): "in front" is the table's app
// matching the requested name as the platform matches it (`matches`), or any other app having come to the
// front since the open.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform

enum OpenedApp {
    /// How the wait after a successful open ended.
    enum Arrival: Equatable, Sendable {
        case frontmost
        /// An excluded app is in front: the turn ends.
        case excluded
        /// OnlySky's own window stayed in front: the turn ends.
        case behindOwnWindow
        /// Still not in front at the end of the wait.
        case notFrontmost
        /// The table could not be read until the end of the wait (the message, ready to show).
        case unreadable(String)
        case cancelled
    }

    /// Partial matches need at least this many characters, as in the platform's `AppResolver`.
    static let minimumPartialLength = 3

    /// The table's app is the one requested: another app came to the front since the open (`before` is the
    /// bundle ID in front before it), or the app's name or bundle name matches `requested` (the requested app
    /// was already in front). `before` nil: not known, only the name counts.
    static func isRequestedApp(_ requested: String, in table: UISnapshot, leaving before: String?) -> Bool {
        if let before, !table.bundleID.isEmpty, table.bundleID != before { return true }
        return [table.appName, bundleName(table.bundleID)].contains { matches(requested, name: $0) || SoundAlike.isHeard(requested, as: $0) }
    }

    /// `AppResolver`'s tiers: the same name (also ignoring spaces), its last words, a prefix of it, or a
    /// prefix of one of its words; partial tiers from `minimumPartialLength` characters.
    static func matches(_ requested: String, name raw: String) -> Bool {
        let query = normalize(requested)
        let name = normalize(raw)
        guard !query.isEmpty, !name.isEmpty else { return false }
        if name == query || name.replacingOccurrences(of: " ", with: "") == query.replacingOccurrences(of: " ", with: "") {
            return true
        }
        guard query.count >= minimumPartialLength else { return false }
        let nameWords = name.split(separator: " ")
        let queryWords = query.split(separator: " ")
        if nameWords.count > queryWords.count, Array(nameWords.suffix(queryWords.count)) == queryWords { return true }
        return name.hasPrefix(query) || (" " + name).contains(" " + query)
    }

    /// `requested` names an excluded app: the platform could resolve it to one of `excluded`'s known names,
    /// or it contains one as whole words («1Password 8»). Errs towards refusing.
    static func namesExcludedApp(_ requested: String, excluded: Set<String>) -> Bool {
        let query = normalize(requested)
        guard !query.isEmpty else { return false }
        return excludedNames(excluded).contains { name in
            let normalized = normalize(name)
            return !normalized.isEmpty && (matches(requested, name: name) || (" \(query) ").contains(" \(normalized) "))
        }
    }

    /// Names of the default excluded apps, as the platform may find them (file name and Italian name).
    static let knownNames: [String: [String]] = [
        "com.1password.1password": ["1Password"],
        "com.agilebits.onepassword7": ["1Password 7", "1Password"],
        "com.apple.passwords": ["Passwords", "Password"],
        "com.apple.keychainaccess": ["Keychain Access", "Accesso Portachiavi", "Portachiavi"],
        "com.bitwarden.desktop": ["Bitwarden"],
        "org.keepassxc.keepassxc": ["KeePassXC"],
        "com.lastpass.lastpass": ["LastPass"],
        "local.onlysky.app": ["OnlySky"],
    ]

    /// Bundle-ID components that say nothing about the app: the one before them names it.
    static let genericComponents: Set<String> = ["app", "application", "desktop", "mac", "macos", "osx", "client", "helper", "mobile"]

    /// The known names of every excluded ID, plus the name its bundle ID suggests (`com.bank.app` → "bank").
    static func excludedNames(_ excluded: Set<String>) -> [String] {
        excluded.sorted().flatMap { id -> [String] in
            let lowered = id.lowercased()
            let derived = bundleName(lowered)
            return (knownNames[lowered] ?? []) + (derived.isEmpty ? [] : [derived])
        }
    }

    /// The bundle ID's last component, or the one before it when the last is generic.
    static func bundleName(_ bundleID: String) -> String {
        let parts = bundleID.split(separator: ".").map(String.init)
        guard let last = parts.last else { return "" }
        if genericComponents.contains(last.lowercased()), parts.count >= 2 { return parts[parts.count - 2] }
        return last
    }

    /// As `AppResolver.normalize`: case, diacritics and width folded, a trailing ".app" dropped, anything
    /// but letters and digits as single spaces.
    static func normalize(_ name: String) -> String {
        var text = name
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasSuffix(".app") { text.removeLast(4) }
        let scalars = text.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(scalars).split(separator: " ").joined(separator: " ")
    }
}

extension TurnRun {
    /// After the planner's open (or one with more actions after it) went through: the table read every `refocusPollMs`, for at most
    /// `settleTimeoutMs` (and no more reads than fit in it), until the requested app is in front. With keys to follow
    /// (`opensForMore`) an app still starting gets up to `emptyTableTimeoutMs`, and has a window too: with none a ⌘T is lost. An
    /// app whose elements cannot be read has one when the window server lists it.
    func waitForOpenedApp(_ app: String, leaving before: String?) async -> OpenedApp.Arrival {
        let timeoutMs = opensForMore ? max(timing.settleTimeoutMs, timing.emptyTableTimeoutMs) : timing.settleTimeoutMs
        var deadline = timing.now().addingTimeInterval(Double(timeoutMs) / 1_000)
        let maxReads = timeoutMs / max(1, timing.refocusPollMs) + 1
        var readError: Error?
        var inFront = false
        var reads = 0
        while reads < max(1, maxReads) {
            if reads > 0 { await timing.sleep(timing.refocusPollMs) }
            reads += 1
            guard !isCancelled else { return .cancelled }
            let readAt = timing.now()
            do {
                snapshot = try await deps.ui.snapshot(maxElements: timing.maxElements)
                snapshotReadAt = readAt
                snapshotIsLive = true
                readError = nil
                // OnlySky's own window over it. One that was there before the open may still give way, as below.
                if isBehindOwnWindow, snapshot.bundleID != before || reads >= maxReads || timing.now() >= deadline {
                    switch await waitForAnotherApp() {
                    case .anotherApp:
                        (reads, deadline) = (0, timing.now().addingTimeInterval(Double(timeoutMs) / 1_000))
                        continue
                    case .over: return .cancelled
                    case .secureInput, .timedOut: return .behindOwnWindow
                    }
                }
                // An excluded app that came to the front ends the turn. The one already in front before the
                // open may still give way to the requested app.
                if isExcludedApp(snapshot), snapshot.bundleID != before { return .excluded }
                inFront = OpenedApp.isRequestedApp(app, in: snapshot, leaving: before)
                if inFront, !opensForMore || !snapshot.elements.isEmpty { return .frontmost }
                if inFront, let window = await deps.frontWindow?.frontWindow(), window.bundleID == snapshot.bundleID { return .frontmost }
            } catch {
                readError = error
            }
            if timing.now() >= deadline { break }
        }
        guard !isCancelled else { return .cancelled }
        if let readError { return .unreadable(Messages.snapshotRefreshFailed(readError)) }
        return isExcludedApp(snapshot) ? .excluded : inFront ? .frontmost : .notFrontmost
    }

    /// The open is done: what the model saw (screenshot, table, typed run) was of the app it left.
    func finishOpen(_ arrival: OpenedApp.Arrival) -> StepResult {
        screenshotReference = nil
        modelSnapshot = nil
        resetTypedRun()
        needsFreshSnapshot = snapshotIsLive
        switch arrival {
        case .frontmost:
            return .proceed
        case .excluded:
            return stop(Messages.excludedApp)
        case .behindOwnWindow:
            return stop(Messages.ownWindowStillInFront)
        case .unreadable(let message):
            return stop(message)
        case .notFrontmost, .cancelled:
            return .stop
        }
    }
}
