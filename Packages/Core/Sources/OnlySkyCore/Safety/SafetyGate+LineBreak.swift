// OnlySkyCore — the key that only breaks a line in the field a dictation writes in, pressed with nobody asked: never the one that sends what is
// written, runs it or closes the cell it is in.
//
// No key does in all of them. Return breaks the line of a document and of a notebook's cell, and sends in a chat; ⇧Return breaks it in a chat, and runs the
// cell of a notebook, or the line of a script in an editor. So plain Return only where the field is plainly the document, ⇧Return where nothing is run by it,
// and none where neither is certain: an editor's field that does not say whether it is a file or its assistant, a page served by this Mac.
import OnlySkyContract

extension SafetyGate {
    /// Nil: a field of one line (`hasOneLine`), or no key is certain.
    public func lineBreak(in target: UIElement?, context: GateContext) -> KeyChord? {
        guard dictationRefusal(into: target, context: context) == nil, let target, !Self.isSearchField(target) else { return nil }
        let (plain, withShift) = (KeyChord(modifiers: [], key: "return"), KeyChord(modifiers: [.shift], key: "return"))
        func isApp(_ bundleIDs: Set<String>) -> Bool { SafetyPolicy.matches(context.bundleID, anyOf: bundleIDs) }

        // Chats, whose field may call itself a line.
        if isApp(["com.apple.MobileSMS"]) { return KeyChord(modifiers: [.alt], key: "return") }
        if isApp(SafetyPolicy.defaultMessagingBundleIDs) { return withShift }
        if policy.isMessaging(bundleID: context.bundleID) { return nil }
        if SafetyLexicon.isChatHost(context.pageHost) { return SafetyLexicon.isAddressBar(named: target.label) ? nil : withShift }
        guard !Self.oneLineRoles.contains(target.role) else { return nil }

        let field = FieldName(target.label)
        if field.isForSearching || field.saysReturnRuns { return nil }
        if SafetyLexicon.isSheet(context) { return nil }
        if isApp(SafetyLexicon.assistantEditorBundleIDs) || SafetyLexicon.isHost(context.pageHost, among: SafetyLexicon.editorHosts) {
            switch (field.isFile, field.isForChatting) {
            case (true, false): return plain
            case (false, true): return withShift
            default: return nil
            }
        }
        if let isNotebook = SafetyLexicon.isNotebook(context) { return isNotebook && !field.isForChatting ? plain : nil }
        if let host = context.pageHost {
            if SafetyLexicon.isHost(host, among: ["localhost", "127.0.0.1"]) { return field.isForChatting ? withShift : nil }
            // Notion says nothing of its fields, and breaks the line with it in all of them.
            let isDocument = SafetyLexicon.isDocumentHost(host) && !SafetyLexicon.isHost(host, among: SafetyLexicon.notionHosts)
            return isDocument && !field.isForChatting ? plain : withShift
        }
        // The body of a mail is called a message: no Return sends it.
        if isApp(policy.mailBundleIDs) { return field.isForAssistant ? withShift : plain }
        return isApp(SafetyLexicon.writingBundleIDs.subtracting(["notion.id"])) && !field.isForChatting ? plain : withShift
    }

    /// Where Return is the end of what is written, not a new line.
    public static func hasOneLine(_ target: UIElement?) -> Bool { target.map { oneLineRoles.contains($0.role) || isSearchField($0) } ?? false }
}

/// What a field says of itself: its name, its placeholder or its description, whichever the app gives.
private struct FieldName {
    private let label: String
    private let words: Set<String>
    private let first: String?
    private let namesFile: Bool

    init(_ label: String) {
        // «chat.swift, Editor Group 1» is no chat.
        let parts = label.split(whereSeparator: \.isWhitespace)
        let others = parts.filter { !Self.isFile($0) }
        namesFile = others.count < parts.count
        self.label = label.lowercased()
        let words = TextNormalizer.words(others.joined(separator: " "))
        (self.words, first) = (Set(words), words.first)
    }

    var isForAssistant: Bool { !words.isDisjoint(with: Self.assistant) }
    var isForChatting: Bool { isForAssistant || !words.isDisjoint(with: Self.chat) }
    var isForSearching: Bool { first.map(SafetyLexicon.searchFieldWords.contains) ?? false }
    /// «Type code here and press Enter to run».
    var saysReturnRuns: Bool { !words.isDisjoint(with: ["run", "runs", "execute", "esegui", "eseguire"]) && !words.isDisjoint(with: ["enter", "return", "invio"]) }
    /// The text of a file in an editor. «The editor is not accessible» is said of an assistant's field too.
    var isFile: Bool { namesFile || Self.files.contains { label.contains($0) } }

    /// «main.swift», «main.swift,»
    private static func isFile(_ part: Substring) -> Bool {
        let part = part.trimmingCharacters(in: .punctuationCharacters)
        guard let dot = part.lastIndex(of: "."), dot > part.startIndex else { return false }
        let ending = part[part.index(after: dot)...]
        return (1...10).contains(ending.count) && ending.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } && ending.contains(where: \.isLetter)
    }

    private static let files = ["editor group", "gruppo di editor", "gruppo editor", "editor for ", "editor per ", "editor di ", "source editor", "editor sorgente"]
    private static let assistant: Set<String> = [
        "ask", "asks", "asking", "prompt", "prompts", "chat", "assistant", "agent", "copilot", "gemini", "claude", "chatgpt", "codex", "cody",
        "chiedi", "chiedere", "domanda", "domande", "assistente", "agente",
    ]
    private static let chat: Set<String> = [
        "message", "messages", "reply", "replies", "respond", "response", "answer", "comment", "comments", "send",
        "messaggio", "messaggi", "rispondi", "risposta", "commento", "commenti", "commenta", "invia",
    ]
}

extension SafetyLexicon {
    static let notionHosts: Set<String> = ["notion.so", "notion.site", "app.notion.com"]

    /// Editors with an assistant's field beside the file, the two of which break a line with another key.
    static let assistantEditorBundleIDs: Set<String> = editorBundleIDs.subtracting(["com.panic.Nova"]).union(["com.apple.dt.Xcode"])

    /// The same editors in a browser.
    static let editorHosts: Set<String> = ["vscode.dev", "github.dev"]

    /// Cells of code that ⇧Return runs.
    private static let notebookHosts: Set<String> = [
        "colab.research.google.com", "kaggle.com", "databricks.com", "azuredatabricks.net", "deepnote.com", "hex.tech", "observablehq.com", "datalore.jetbrains.com",
        "cocalc.com", "mybinder.org", "wolframcloud.com", "sagemaker.aws", "noteable.io", "ml.azure.com",
    ]
    private static let notebookBundleIDs: Set<String> = ["org.jupyter.jupyterlab-desktop", "com.wolfram.Mathematica"]
    private static let notebookTitles: Set<String> = ["jupyter", "jupyterlab", "jupyter notebook", "marimo", "zeppelin", "apache zeppelin"]

    /// Nil: it is none. False: it may be one, and no key is certain.
    static func isNotebook(_ context: GateContext) -> Bool? {
        if SafetyPolicy.matches(context.bundleID, anyOf: notebookBundleIDs) { return true }
        guard let host = context.pageHost else { return nil }
        if isHost(host, among: notebookHosts) { return true }
        // Served by anybody: known by the name a page ends its title with. Before the end the page may only be about it, or the browser says something more there.
        let parts = titleParts(context), names = parts.map { part in notebookTitles.contains { part == $0 || part.hasPrefix($0 + " (") } }
        if names.last == true { return true }
        return names.contains(true) || parts.contains { $0.hasSuffix(".ipynb") } ? false : nil
    }

    private static let sheetBundleIDs: Set<String> = ["com.microsoft.Excel", "com.apple.iWork.Numbers", "com.apple.Numbers"]
    private static let sheetHosts: Set<String> = ["excel.cloud.microsoft"]
    private static let sheetTitles: Set<String> = ["google sheets", "fogli google", "google tabellen", "hojas de cálculo de google", "planilhas google"]
    private static let sheetFiles = [".xlsx", ".xls", ".ods"]
    /// One app for all of its documents: its window says which it is, or only the file's name.
    private static let officeBundleIDs: Set<String> = ["org.libreoffice.script", "org.openoffice.script"]
    private static let officeTexts = ["writer", "impress", "draw", ".odt", ".doc", ".docx", ".rtf", ".txt", ".odp", ".ppt", ".pptx", ".odg"]

    /// Return closes the cell, and what comes next would go in another one.
    static func isSheet(_ context: GateContext) -> Bool {
        if SafetyPolicy.matches(context.bundleID, anyOf: sheetBundleIDs) || isHost(context.pageHost, among: sheetHosts) { return true }
        let parts = titleParts(context)
        // In doubt it is one.
        if SafetyPolicy.matches(context.bundleID, anyOf: officeBundleIDs) { return !parts.contains { part in officeTexts.contains(where: part.hasSuffix) } }
        return context.pageHost != nil && parts.contains { part in sheetTitles.contains(part) || sheetFiles.contains(where: part.hasSuffix) }
    }

    /// The parts of a page's title, but for what the browser adds: its name, the profile's after it («… - Google Chrome – Lavoro»), what the page is playing.
    private static func titleParts(_ context: GateContext) -> [String] {
        let app = context.appName.lowercased()
        let parts = (context.windowTitle ?? "").lowercased().replacingOccurrences(of: #"\s[—–|-]\s"#, with: "\n", options: .regularExpression).split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let isBrowser = { (part: String) in part == app || browserNames.contains { part == $0 || part.hasPrefix($0 + " (") } }
        let page = parts.lastIndex(where: isBrowser).map { parts[..<$0] } ?? parts[...]
        return page.filter { !isBrowser($0) && !tabStates.contains($0) }
    }

    private static let tabStates: Set<String> = [
        "audio playing", "audio muted", "camera recording", "microphone recording", "camera and microphone recording", "riproduzione audio", "riproduzione audio in corso", "audio disattivato",
    ]

    private static let browserNames: Set<String> = ["google chrome", "microsoft edge", "microsoft\u{200B} edge", "brave", "vivaldi", "opera", "arc", "chromium", "mozilla firefox", "firefox", "safari"]
}
