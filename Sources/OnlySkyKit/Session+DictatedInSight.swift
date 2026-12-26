// OnlySkyKit — what was dictated must not reach a model in a picture that nobody asked for: the ones that an alert takes by itself (`Session+AlertWatch`).
//
// Once the dictation is over its text is still in a window, in front or beside others, and may come back into sight much later: a tab, a document opened
// again. So before each of those pictures, and once more before it is sent, the Mac reads the windows of the apps dictated into. An app that cannot be
// read, or not to the end, may be showing it; and so may one whose windows never told that text, as a page that draws it by itself: "not there" counts only
// once it has been there. So they are read as soon as the dictation ends too, before the owner deletes it.
//
// Of the text nothing is kept but numbers made from its words, four in a row at a time: a word corrected by the app, or changed since, hides none of the rest.
import Foundation
import OnlySkyContract
import OnlySkyPlatform

struct DictatedTrace: Sendable {
    let draft: Int
    let bundleID: String
    /// How many words in a row: fewer when there were no more.
    let length: Int
    let runs: Set<Int>
    /// Its app's windows have told it, at least once.
    var wasFound = false

    /// Nil: no words in it.
    init?(_ text: String, draft: Int, in bundleID: String) {
        let words = Self.words(text)
        guard !words.isEmpty else { return nil }
        (self.draft, self.bundleID, length) = (draft, bundleID, min(4, words.count))
        runs = Self.runs(of: length, in: words)
    }

    /// The drafts of `traces` of which some is in `text`.
    static func drafts(of traces: [DictatedTrace], in text: some StringProtocol) -> Set<Int> {
        let words = words(text)
        return Set(Dictionary(grouping: traces, by: \.length).flatMap { length, traces in
            let runs = runs(of: length, in: words)
            return traces.filter { !$0.runs.isDisjoint(with: runs) }.map(\.draft)
        })
    }

    private static func words(_ text: some StringProtocol) -> [Substring] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }
    }

    private static func runs(of length: Int, in words: [Substring]) -> Set<Int> {
        guard words.count >= length else { return [] }
        return Set((0...words.count - length).map { words[$0..<$0 + length].hashValue })
    }
}

extension Session {
    func mayShowDictated() async -> Bool {
        let traces = shared.withLock { $0.dictatedTraces }
        guard !traces.isEmpty else { return false }
        let open = deps.openApps?().map(\.bundleID)
        var mayShow = false
        // An app that is not open shows nothing. Once one may, another is read only for what it has never told.
        for (app, traces) in Dictionary(grouping: traces, by: \.bundleID) where open?.contains(app) ?? true {
            if mayShow, traces.allSatisfy(\.wasFound) { continue }
            if await self.mayShow(traces, in: app) { mayShow = true }
        }
        return mayShow
    }

    private func mayShow(_ traces: [DictatedTrace], in app: String) async -> Bool {
        guard !deps.secureInput.isEnabled, deps.screenIsLocked?() != true, !CaptureGuard.isExcluded(app, by: neverLookedAt),
              let windows = await deps.appWindows?.read(app) else { return true }
        // The first line is the title, and a document may be named after its text: that says nothing of what is told below.
        let found = windows.reduce(into: Set<Int>()) { $0.formUnion(DictatedTrace.drafts(of: traces, in: $1.text.drop { $0 != "\n" })) }
        shared.withLock { state in
            for index in state.dictatedTraces.indices where found.contains(state.dictatedTraces[index].draft) { state.dictatedTraces[index].wasFound = true }
        }
        return !found.isEmpty || traces.contains { !$0.wasFound } || windows.count >= AppWindowText.maxWindows || windows.contains {
            !$0.isComplete || $0.text.utf16.count >= AppWindowText.maxValue || !DictatedTrace.drafts(of: traces, in: $0.text).isEmpty
        }
    }

    /// As a dictation ends, for an alert that looks at the screen, or one asked for later; once its last words have had the time to be in the window.
    func findDictated() async {
        await timing.sleep(timing.dictationReads * timing.dictationReadMs)
        guard shared.withLock({ !$0.stopped && $0.dictation == nil }) else { return }
        _ = await mayShowDictated()
    }
}

extension Messages {
    static var alertWaitsForDictated: String {
        tr("Quello che hai dettato può essere ancora in una finestra: finché c'è non guardo lo schermo per i tuoi avvisi.",
           "What you dictated may still be in a window: while it’s there I won’t look at the screen for your alerts.")
    }
}
