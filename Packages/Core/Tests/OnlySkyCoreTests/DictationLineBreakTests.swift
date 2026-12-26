// The key that breaks a line in a dictation, field by field: never the one that sends what is written, runs it or closes the cell it is in.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private enum Break: String { case plain, shift, option, none }

private struct Place: CustomStringConvertible, Sendable {
    let app: String
    let field: String
    let expected: Break
    var host: String?
    var title: String?
    var role = "AXTextArea"

    init(_ app: String, _ field: String, _ expected: Break, host: String? = nil, title: String? = nil, role: String = "AXTextArea") {
        (self.app, self.field, self.expected, self.host, self.title, self.role) = (app, field, expected, host, title, role)
    }

    var description: String { "\(app) \(host ?? "") \(title ?? "") «\(field)»" }
}

private let code = "com.microsoft.VSCode", cursor = "com.todesktop.230313mzl4w4u92", chrome = "com.google.Chrome"

@Suite("Dictation — the key that breaks a line")
struct DictationLineBreakTests {
    @Test("Return only where the field is plainly the document; ⇧Return in a chat; none where neither is certain", arguments: [
        // Documents.
        Place("com.apple.TextEdit", "", .plain), Place("com.apple.Notes", "Testo della nota", .plain), Place("com.apple.iWork.Pages", "", .plain), Place("com.microsoft.Word", "Documento1", .plain),
        Place(chrome, "Contenuto del documento", .plain, host: "docs.google.com", title: "Appunti - Documenti Google"),
        // A mail is sent by no Return; what is asked of an assistant in it is.
        Place("com.apple.mail", "corpo del messaggio", .plain), Place("com.microsoft.Outlook", "Ask Copilot", .shift), Place("com.apple.mail", "Oggetto", .none, role: "AXTextField"),
        // Chats.
        Place("com.apple.MobileSMS", "Messaggio", .option, role: "AXTextField"), Place("net.whatsapp.WhatsApp", "Scrivi un messaggio", .shift), Place(chrome, "Scrivi", .shift, host: "web.whatsapp.com"),
        Place(chrome, "Message", .shift, host: "chat.example.com"), Place("com.example.assistant", "", .shift), Place("net.whatsapp.WhatsApp", "Cerca", .none, role: "AXTextField"),
        // An editor: its file, its assistant, and what does not say which.
        Place(code, "main.swift, Editor Group 1", .plain), Place(code, "chat.py, Editor Group 1", .plain), Place(code, "The editor is not accessible at this time. Press Option+F1 for options.", .none),
        Place(code, "Chat Input, type to ask questions or type / for topics, press enter to send out the request", .shift), Place(cursor, "Chat Input", .shift), Place(cursor, "", .none),
        Place(cursor, "Plan, @ for context", .none), Place("com.apple.dt.Xcode", "Source Editor", .plain), Place("com.apple.dt.Xcode", "Message", .shift), Place("com.jetbrains.intellij", "Editor for Main.java", .plain),
        // An assistant beside a document.
        Place(chrome, "Enter a prompt here", .shift, host: "docs.google.com", title: "Appunti - Google Docs"), Place("com.microsoft.Word", "Ask Copilot", .shift), Place(chrome, "Add a comment", .shift, host: "docs.google.com"),
        // Notion does not say which is which: ⇧Return breaks the line in both.
        Place("notion.id", "", .shift), Place(chrome, "", .shift, host: "www.notion.so"),
        // A notebook runs its cell with ⇧Return.
        Place(chrome, "", .plain, host: "colab.research.google.com"), Place(chrome, "", .plain, host: "localhost", title: "analisi - JupyterLab"), Place(chrome, "", .plain, host: "hub.example.edu", title: "analisi - Jupyter Notebook"),
        Place(code, "", .none, title: "analisi.ipynb — progetto"), Place("com.wolfram.Mathematica", "", .plain), Place(chrome, "", .none, host: "chat.example.com", title: "Jupyter - Assistente - Google Chrome"), Place(chrome, "Enter a prompt here", .none, host: "colab.research.google.com"),
        // In a browser with more than one profile, or while a page plays something.
        Place(chrome, "", .plain, host: "hub.example.edu", title: "analisi - JupyterLab - Google Chrome – Lavoro"), Place(chrome, "", .plain, host: "hub.example.edu", title: "analisi - Jupyter Notebook - Google Chrome - Persona 1"),
        Place(chrome, "", .plain, host: "hub.example.edu", title: "analisi - JupyterLab - Audio playing - Google Chrome – Lavoro"), Place(chrome, "", .plain, host: "hub.example.edu", title: "analisi (2) - JupyterLab — Mozilla Firefox"),
        Place(chrome, "", .plain, host: "hub.example.edu", title: "analisi - JupyterLab - Google Chrome (Incognito)"), Place(chrome, "", .plain, host: "hub.example.edu", title: "JupyterLab (auto-1) - Google Chrome"),
        // Edge says the profile before its own name; elsewhere it is a page about it.
        Place(chrome, "", .none, host: "hub.example.edu", title: "analisi - JupyterLab - Lavoro - Microsoft\u{200B} Edge"), Place(chrome, "", .none, host: "forum.example.com", title: "python - JupyterLab - Stack Overflow"),
        Place(chrome, "", .shift, host: "forum.example.com", title: "Come installare JupyterLab - Forum"),
        // Other notebooks, and one that is open somewhere unknown.
        Place(chrome, "", .plain, host: "zeppelin.example.com", title: "Analisi - Zeppelin - Google Chrome"), Place(chrome, "", .plain, host: "ml.azure.com", title: "analisi.ipynb - Azure Machine Learning"),
        Place(chrome, "", .none, host: "example.com", title: "analisi.ipynb - Archivio"),
        // An editor in the browser is an editor.
        Place(chrome, "", .none, host: "github.dev", title: "analisi.ipynb - prova - GitHub"), Place(chrome, "main.py, Editor Group 1", .plain, host: "vscode.dev", title: "main.py - prova - Visual Studio Code"), Place(chrome, "Chat Input", .shift, host: "vscode.dev"),
        // This Mac serves anything.
        Place(chrome, "Send a message", .shift, host: "localhost"), Place(chrome, "Come posso aiutarti?", .none, host: "localhost"), Place(chrome, "", .none, host: "127.0.0.1"),
        // The cell of a sheet is closed by Return.
        Place("com.microsoft.Excel", "", .none), Place("com.apple.iWork.Numbers", "", .none), Place(chrome, "", .none, host: "docs.google.com", title: "Spese - Fogli Google"),
        Place(chrome, "", .none, host: "docs.google.com", title: "Spese - Fogli Google - Google Chrome – Lavoro"), Place(chrome, "", .none, host: "excel.cloud.microsoft", title: "Cartel1 - Excel"),
        Place("org.libreoffice.script", "", .none, title: "Spese.ods — LibreOffice Calc"), Place("org.libreoffice.script", "", .none, title: "Senza nome 1 - LibreOffice Calc"), Place("org.libreoffice.script", "", .none, title: "Spese.ods"),
        Place("org.libreoffice.script", "", .none, title: "Senza nome 1"), Place("org.libreoffice.script", "", .plain, title: "Lettera.odt — LibreOffice Writer"), Place("org.libreoffice.script", "", .plain, title: "Lettera.docx"),
        // Where something is looked for.
        Place(chrome, "Search or ask", .none, host: "example.com"),
    ])
    fileprivate func table(_ place: Place) {
        let gate = SafetyGate(policy: SafetyPolicy(profile: .relaxed))
        let context = GateContext(utterance: "", appName: "App", bundleID: place.app, holdsDraft: true, pageHost: place.host, windowTitle: place.title ?? "")
        let key: KeyChord? = switch place.expected {
        case .plain: KeyChord(modifiers: [], key: "return")
        case .shift: KeyChord(modifiers: [.shift], key: "return")
        case .option: KeyChord(modifiers: [.alt], key: "return")
        case .none: nil
        }
        #expect(gate.lineBreak(in: element(1, place.field, role: place.role), context: context) == key)
    }

    @Test("Another chat, known only by its kind: none")
    func unknownChat() {
        var policy = SafetyPolicy()
        policy.declaresMessaging = { $0 == "com.example.chat" }
        let context = GateContext(utterance: "", appName: "App", bundleID: "com.example.chat")
        #expect(SafetyGate(policy: policy).lineBreak(in: element(1, "Messaggio", role: "AXTextArea"), context: context) == nil)
    }
}
