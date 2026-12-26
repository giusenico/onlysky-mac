// Every sentence that the list of «cosa posso dire?» shows is still understood, in both languages, as the table says: by the functions that hear
// it, all of them, so that none is taken for something else too.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private struct Row: CustomTestStringConvertible, Sendable {
    let said: String
    let meaning: HelpMeaning
    let moment: HelpMoment
    var testDescription: String { said }

    static let all: [Row] = HelpTable.all.flatMap { section in
        zip(section.sentences, section.meanings).flatMap { [Row(said: $0.italian, meaning: $1, moment: section.moment), Row(said: $0.english, meaning: $1, moment: section.moment)] }
    }
}

/// The window that `moment` is about.
private func window(_ moment: HelpMoment) -> UISnapshot? {
    switch moment {
    case .browser: snapshot([], bundleID: "com.apple.Safari")
    case .writing, .selection: snapshot([element(1, "Testo", role: "AXTextArea", value: "Caro Marco", focused: true)], bundleID: "com.apple.TextEdit")
    case .always, .finder, .controls: nil
    }
}

/// What takes `said`, each on its own.
private func hears(_ said: String, at moment: HelpMoment) -> [HelpMeaning] {
    let grammar = InstantGrammar(), filter = OpenMicFilter()
    var found: [HelpMeaning] = []
    func add(_ meaning: HelpMeaning?) { if let meaning { found.append(meaning) } }
    if grammar.isStop(said, whileRunning: false) { add(.stop) }
    if filter.isStopListening(said) { add(.stopListening) }
    add(grammar.speakerMode(said).map(HelpMeaning.speakers))
    let bar = BarPhrases.commands(said)
    if !bar.isEmpty { add(.bar(bar)) }
    add(PacePhrases.command(said).map(HelpMeaning.pace))
    add(NumberPhrases.command(said).map(HelpMeaning.numbers))
    add(NumberPhrases.order(said).map(HelpMeaning.number))
    add(AlertPhrases.command(said).map(HelpMeaning.alerts))
    if let alert = PlainAlert(said) { add(.alert(alert)) } else if AlertPhrases.isForLater(said) { add(.plannedAlert) }
    add(RingPhrases.snooze(said).map { .snooze(seconds: $0.seconds) })
    add(SelectedTextPhrases.order(in: said).map(HelpMeaning.selection))
    if DictationPhrases.opening(said) == "" { add(.startsDictation) }
    if DictationPhrases.ends(said) { add(.endsDictation) }
    if PreferencePhrases.command(said) != nil { add(.remember) }
    if BackgroundQuestion.isAsked(said) { add(.askBackground) }
    if BackgroundStop(said) != nil { add(.stopBackground) }
    if DrawingPhrases.clears(said) || ReadOnPhrases.asks(said) || RepeatPhrases.times(said) != nil || HelpPhrases.command(said, isUp: true) != nil { add(.planned) }
    add(BoardPhrases.opening(said).map(HelpMeaning.board))
    if filter.replacement(in: said) != nil { add(.instead) }
    switch Router().route(said, snapshot: window(moment)) {
    case .instant(let actions):
        if let steady = SteadyScroll.start(said), actions == [steady.step] { add(.scrollsOn(steady)) } else { add(.does(actions)) }
    case .webSearch: add(.search)
    case .background: add(.inBackground)
    case .stop, .element, .executor, .planner: break
    }
    return found
}

@Suite("The sentences of «cosa posso dire?»")
struct HelpTableTests {
    @Test("Each is understood as the table says, and as nothing else", arguments: Row.all)
    fileprivate func isUnderstood(_ row: Row) {
        #expect(hears(row.said, at: row.moment) == (row.meaning == .planned ? [] : [row.meaning]))
    }

    @Test("First what fits the app in front, then the rest")
    func order() {
        func headings(_ scene: HelpScene) -> [String] { HelpTable.sections(for: scene).map(\.heading.italian) }
        let general = headings(HelpScene())
        #expect(general.first == "App e ricerche" && !general.contains("Nel browser") && !general.contains("Per premere qualcosa"))
        #expect(headings(HelpScene(app: .browser, hasControls: true)) == ["Nel browser", "Per premere qualcosa"] + general)
        #expect(headings(HelpScene(app: .finder)) == ["Nel Finder"] + general)
        #expect(headings(HelpScene(isWriting: true, hasControls: true)) == ["Per premere qualcosa", "Per dettare", "Sul testo selezionato"] + general)
        #expect(headings(HelpScene(app: .browser, hasSelection: true, hasControls: true)) == ["Sul testo selezionato", "Nel browser", "Per premere qualcosa"] + general)
    }

    @Test("What is said to correct a dictation is no text of it")
    func whileDictating() throws {
        let section = try #require(HelpTable.all.first { $0.heading.italian == "Per dettare" })
        for words in section.sentences.dropFirst() { #expect(DictationPhrases.isOrder(words.italian) && DictationPhrases.isOrder(words.english), "\(words)") }
    }

    @Test("Few, short, and never twice")
    func fewAndShort() {
        let sentences = HelpTable.all.flatMap(\.sentences)
        #expect(Set(sentences.map(\.italian)).count == sentences.count && Set(sentences.map(\.english)).count == sentences.count)
        for words in sentences + HelpTable.all.map(\.heading) {
            for text in [words.italian, words.english] { #expect((3...48).contains(text.count) && text.first?.isUppercase == true, "\(text)") }
        }
        for section in HelpTable.all { #expect((3...5).contains(section.sentences.count)) }
    }
}
