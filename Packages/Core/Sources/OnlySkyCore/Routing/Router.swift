// OnlySkyCore — the local router: picks the cheapest level that can handle an utterance.
import Foundation
import OnlySkyContract

public enum Route: Equatable, Sendable {
    /// Level 0: a stop phrase (or an utterance with no words): stop everything, act on nothing.
    case stop
    /// Level 1: instant command from the grammar.
    case instant([Action])
    /// Level 1 too: search the web for this text, as spoken (`InstantGrammar.webSearch`). Core does not know which
    /// browser to use: the session builds the actions.
    case webSearch(String)
    /// Level 3: one element matched by label.
    case element(ElementMatch)
    /// Level 4: the Haiku executor over the element table.
    case executor
    /// Level 5: the vision planner (screenshot): no snapshot, or too few actionable elements.
    case planner
    /// Level 6: a long task to run in the background; carries the task text.
    case background(String)
}

extension Route {
    /// Stable name for the journal (`TurnRecord.route`).
    public var name: String {
        switch self {
        case .stop: return "stop"
        case .instant, .webSearch: return "instant"
        case .element: return "element"
        case .executor: return "executor"
        case .planner: return "planner"
        case .background: return "background"
        }
    }
}

public struct Router: Sendable {
    public let grammar: InstantGrammar
    public let matcher: ElementMatcher
    public let minActionableElements: Int

    public init(grammar: InstantGrammar = .init(), matcher: ElementMatcher = .init(), minActionableElements: Int = 5) {
        self.grammar = grammar
        self.matcher = matcher
        self.minActionableElements = minActionableElements
    }

    /// Order: stop → background request → instant grammar → web search → a browser's tab by number → the app in front to close → unique element → what is certain only in the app in front (its window, a call, words to find) → executor (enough enabled,
    /// interactive elements) → planner. An utterance with no words routes to `.stop`: nothing to do, and
    /// no model is called for it. Pass `whileRunning: true` while a task runs: "annulla"/"cancel" then stop
    /// it instead of being Undo. `opensByItself`: false when a model is to pick the app (`PreferencePhrases.mayPickApp`): no instant
    /// command that opens one, and no web search.
    public func route(_ utterance: String, snapshot: UISnapshot?, whileRunning: Bool = false, opensByItself: Bool = true) -> Route {
        if TextNormalizer.normalize(utterance).isEmpty || grammar.isStop(utterance, whileRunning: whileRunning) {
            return .stop
        }
        if let task = Self.backgroundTask(utterance) { return .background(task) }
        if let actions = grammar.match(utterance), opensByItself || !actions.contains(where: { if case .open = $0 { true } else { false } }),
           let fitting = Self.fitting(actions, to: utterance, in: snapshot) {
            return .instant(fitting)
        }
        if opensByItself, let query = grammar.webSearch(utterance) { return .webSearch(query) }
        guard let snapshot else { return .planner }
        if SafetyPolicy.matches(snapshot.bundleID, anyOf: SafetyPolicy.defaultBrowserBundleIDs), let tab = grammar.numberedTab(utterance) { return .instant([tab]) }
        if QuitRequest.isWhole(utterance, front: snapshot) { return .instant([.key(KeyChord(modifiers: [.cmd], key: "q"))]) }
        if let match = matcher.match(utterance, in: snapshot) { return .element(match) }
        if let actions = FrontAppPhrases.actions(utterance, in: snapshot) ?? FindInPage.actions(utterance, in: snapshot) { return .instant(actions) }
        if let route = CallPhrases.route(utterance, in: snapshot) { return route }
        let actionable = snapshot.elements.lazy.filter(ElementRoles.isActionable).count
        return actionable >= minActionableElements ? .executor : .planner
    }

    /// What `actions` come to on the screen in front, or nil when they are not for it: a control has the very name of the key («premi
    /// Spazio»), or there is no text around the cursor to write in or correct (`EditPhrases`).
    private static func fitting(_ actions: [Action], to utterance: String, in snapshot: UISnapshot?) -> [Action]? {
        guard let snapshot, case .key(let chord)? = actions.first else { return actions }
        if KeyPhrases.namesKeys(TextNormalizer.words(utterance)) {
            guard actions.count == 1, chord.modifiers.isEmpty else { return actions }
            let names = EnglishLabel.queries(utterance) ?? ElementMatcher.labelQuery(utterance).map { [$0] } ?? []
            let isControl = snapshot.elements.contains { ElementRoles.isActionable($0) && names.contains(TextNormalizer.normalize($0.label)) }
            return isControl ? nil : actions
        }
        if actions == PagePhrases.printing, SafetyPolicy.matches(snapshot.bundleID, anyOf: SafetyLexicon.editorBundleIDs.union(["com.apple.finder"])) { return nil }
        if actions == PagePhrases.top || actions == PagePhrases.bottom { return PagePhrases.ends(actions, in: snapshot) }
        guard EditPhrases.needText(actions) else { return actions }
        guard let focused = snapshot.elements.first(where: \.focused), SafetyLexicon.isTextInput(focused), !focused.secure else { return nil }
        guard actions.allSatisfy({ $0 == EditPhrases.lineBreak[0] }) else { return actions }
        if SafetyPolicy.matches(snapshot.bundleID, anyOf: EditPhrases.chatsWithLineBreak) { return actions.flatMap { _ in EditPhrases.chatLineBreak } }
        // The key a dictation would press there: ⇧↩ runs the cell of a notebook, and ↩ sends the only line of a form.
        let context = GateContext(utterance: "", appName: snapshot.appName, bundleID: snapshot.bundleID, pageHost: snapshot.pageHost, windowTitle: snapshot.windowTitle)
        return SafetyGate().lineBreak(in: focused, context: context).map { key in actions.map { _ in .key(key) } }
    }

    // MARK: - Background requests

    private static let backgroundMarkers = "(in background|in sottofondo|con calma|in the background)"
    private static let prefixPattern = #"^\s*"# + backgroundMarkers + #"(?=$|[\s,:;.\-–—])[\s,:;.\-–—]*"#

    /// "Take your time and…", "no rush, but…": "take your time with it" is not one.
    private static let noRushPattern = #"^\s*((ok|okay|please|hey)\W+)?(take your time|(there[’']?s )?no (rush|hurry))(\s*[,:;.\-–—]+\s*(and|but|just|so)?|\s+(and|but))\s+(?=\S)"#
    private static let tellingPattern = #"^(there|it|that|this|you can (hear|see)|i (can )?(hear|see)|we (can )?(hear|see))\b(?![’']?s? go\b)"#

    /// "in background riordina i download", "con calma …", "in the background …" → the task text, as
    /// spoken, without trailing sentence punctuation. At the end of the sentence a marker counts less (`trailingBackgroundTask`): "metti
    /// musica in sottofondo" or "scorri giù con calma" are ordinary requests. Nil if nothing follows the marker.
    static func backgroundTask(_ utterance: String) -> String? {
        let options: String.CompareOptions = [.regularExpression, .caseInsensitive]
        guard let marker = utterance.range(of: prefixPattern, options: options) ?? utterance.range(of: noRushPattern, options: options) else {
            return trailingBackgroundTask(utterance)
        }
        var text = String(utterance[marker.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        // "In the background there is a dog": it tells, it asks for nothing.
        guard text.range(of: tellingPattern, options: options) == nil else { return nil }
        while let last = text.last, ".!?…".contains(last) {
            text.removeLast()
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return TextNormalizer.normalize(text).isEmpty ? nil : text
    }
}
