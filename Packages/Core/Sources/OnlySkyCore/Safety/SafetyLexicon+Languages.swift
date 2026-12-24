// OnlySkyCore — what cannot be undone, on labels that are neither Italian nor English. The owner's Mac may speak another language, and a
// page always may: a short list of the orders that send, pay, buy, publish or delete, and of the ones never carried out.
import Foundation
import OnlySkyContract

extension SafetyLexicon {
    /// Never pressed: the Trash emptied, files deleted at once, FileVault turned off.
    static let deniedForeignPhrases: [String] = prepared([
        "Papierkorb entleeren", "Papierkorb leeren", "Papierkorb sicher entleeren", "sofort löschen", "FileVault deaktivieren",
        "vider la corbeille", "supprimer immédiatement", "désactiver FileVault",
        "vaciar papelera", "vaciar la papelera", "vaciar basurero", "eliminar inmediatamente", "desactivar FileVault",
        "esvaziar o lixo", "esvaziar lixo", "esvaziar lixeira", "esvaziar a lixeira", "apagar imediatamente", "desativar FileVault",
        "prullenmand legen", "leeg prullenmand", "direct verwijderen", "opróżnij kosz", "töm papperskorgen",
        "очистить корзину", "удалить немедленно", "휴지통 비우기",
    ])
    /// The same where words are not divided: found anywhere in the label.
    static let deniedForeignParts = ["ゴミ箱を空にする", "すぐに削除", "清倒废纸篓", "清空废纸篓", "清倒垃圾桶", "清空垃圾桶", "立即删除", "휴지통비우기"].map(TextNormalizer.normalize)

    /// Verbs that open or close a short label as an order («Nachricht senden», "Supprimer le message", «Pagar 20 €»).
    private static let foreignVerbs = Set(prepared([
        "senden", "absenden", "versenden", "löschen", "kaufen", "bezahlen", "bestellen", "überweisen", "veröffentlichen", "kündigen",
        "supprimer", "envoyer", "acheter", "publier", "désinstaller",
        "eliminar", "borrar", "enviar", "comprar", "pagar", "publicar", "transferir", "suscribirse", "desinstalar", "excluir", "apagar",
        "verwijderen", "verzenden", "versturen", "betalen", "kopen", "publiceren",
        "usuń", "wyślij", "kup", "kupuję", "zapłać", "opublikuj",
        "radera", "skicka", "betala",
        "оплатить", "удалить", "отправить", "купить", "заказать", "опубликовать", "перевести",
        "сплатити", "видалити", "надіслати", "купити",
        "削除", "送信", "購入", "支払う", "注文", "公開", "删除", "刪除", "发送", "發送", "发布", "支付", "付款", "购买", "購買", "下单",
        "삭제", "전송", "보내기", "결제", "구매", "게시",
        "حذف", "إرسال", "شراء", "دفع", "نشر", "מחק", "שלח", "sil", "gönder",
    ]))
    /// Orders only alone or before an amount: in English they are something else ("Wing Commander", "Payer information").
    private static let foreignLoneVerbs = Set(prepared(["payer", "commander", "virer"]))
    /// Only before an amount: alone it is a slider in German ("Regler").
    private static let foreignAmountVerbs = Set(prepared(["régler"]))
    /// Whole orders, wherever they stand on the label.
    private static let foreignPhrases: [String] = prepared([
        "zahlungspflichtig bestellen", "payer maintenant", "passer la commande", "passer commande", "commander maintenant", "valider la commande",
        "realizar pedido", "tramitar pedido", "finalizar compra", "finalizar pedido", "fechar pedido", "bestelling plaatsen",
        "confirmar pago", "confirmar pagamento", "confirmer le paiement", "zahlung bestätigen", "bestelling bevestigen", "złóż zamówienie", "подтвердить заказ",
    ])
    private static let foreignParts = [
        "購入する", "購入を確定", "注文を確定", "注文する", "削除する", "送信する", "支払いを確定", "公開する", "立即购买", "立即購買", "提交订单", "提交訂單", "确认付款", "確認付款", "立即支付",
        "결제하기", "구매하기", "삭제하기", "주문하기",
    ].map(TextNormalizer.normalize)
    /// Beside these a verb only undoes a view («Filter löschen»).
    private static let foreignViews = Set(prepared([
        "filter", "filtre", "filtres", "filtro", "filtros", "filtry", "suche", "recherche", "búsqueda", "busca", "zoekopdracht", "auswahl", "sélection",
        "selección", "seleção", "фильтр", "фильтры", "поиск",
    ]))
    private static let maxForeignWords = 4

    /// What asks on a label in another language, or nil. `text` is in match form.
    static func foreignPhrase(in text: String) -> String? {
        if let phrase = firstPhrase(in: text, from: foreignPhrases) ?? foreignParts.first(where: text.contains) { return phrase }
        let words = text.split(separator: " ").map(String.init)
        guard let first = words.first, let last = words.last, words.count <= maxForeignWords, foreignViews.isDisjoint(with: words) else { return nil }
        if foreignLoneVerbs.contains(first) || foreignAmountVerbs.contains(first) && words.count > 1, words.dropFirst().allSatisfy({ $0.contains(where: \.isNumber) || $0 == "eur" }) { return first }
        let bare = words.filter { !$0.contains(where: \.isNumber) && $0 != "eur" }
        return [first, last, bare.last ?? last].first(where: foreignVerbs.contains)
    }

    // MARK: A button that says nothing

    /// What a window says of the button beside it when that button only says "OK": something for good, money that leaves, somebody else let
    /// into an account. Kept short: every phrase here is a question the owner gets.
    static let graveWindowPhrases: [String] = prepared([
        "can t be undone", "cannot be undone", "can not be undone", "irreversible action", "irreversible operation", "wants access to your",
        "wants to access your", "will have access to your", "will be charged", "wire transfer",
        "non può essere annullata", "non può essere annullato", "non potrà essere annullata", "azione irreversibile", "operazione irreversibile",
        "vuole accedere al tuo", "avrà accesso al tuo", "ti verrà addebitato", "verranno addebitati", "bonifico di",
        "nicht rückgängig gemacht", "ne peut pas être annulée", "no se puede deshacer", "não pode ser desfeita",
    ])
    /// «È irreversibile», "is irreversible": not «un cambiamento irreversibile».
    private static let beforeIrreversible: Set<String> = ["e", "is", "are", "be", "sara", "saranno", "sono", "es", "sera", "est", "ist", "sind"]
    /// Something goes, and for good: in any order and with other words between.
    private static let forGoodWords = Set(prepared(["permanently", "permanentemente", "definitivamente", "définitivement", "endgültig", "permanentment"]))
    private static let goneStems = [
        "delet", "remov", "eras", "elimin", "cancell", "rimoss", "rimuov", "supprim", "efface", "losch", "gelosch", "borr", "exclu", "apag",
    ]
    /// Money that leaves, before its amount.
    private static let amountOnItsWay = #"(?i)\b(transfer|payment|bonifico|trasferimento|pagamento)\s+(of|di)\s+[^\p{L}\d]{0,3}(EUR|USD|GBP|CHF)?\s?\d"#

    private static func isGrave(_ form: String) -> Bool {
        if deniedPhrase(in: form) != nil || firstPhrase(in: form, from: graveWindowPhrases) != nil { return true }
        let words = form.split(separator: " ").map(String.init)
        if words.indices.dropFirst().contains(where: { index in
            words[index].hasPrefix("irrevers") && beforeIrreversible.contains(words[index - 1])
        }) { return true }
        return !forGoodWords.isDisjoint(with: words) && words.contains { word in goneStems.contains(where: word.hasPrefix) }
    }

    /// The nearest window text that makes a generic affirmative serious, as written.
    static func graveWindowText(in texts: [String]) -> String? {
        let near = Array(texts.prefix(nearestWindowTextCount))
        return excerpt(of: near, where: isGrave) ?? near.first { $0.range(of: amountOnItsWay, options: .regularExpression) != nil }
    }

    // MARK: Files handed to a page

    /// The button that accepts the file in the system's Open panel: its own word and the browsers'.
    private static let filePanelButtons = Set(prepared([
        "apri", "open", "carica", "upload", "scegli", "choose", "seleziona", "select", "allega", "attach", "importa", "import", "aggiungi", "add",
        "öffnen", "hochladen", "auswählen", "ouvrir", "importer", "choisir", "sélectionner", "charger", "abrir", "subir", "cargar", "elegir", "seleccionar",
        "carregar", "enviar", "escolher", "selecionar", "openen", "uploaden", "kiezen", "otwórz", "prześlij", "открыть", "загрузить", "выбрать",
        "開く", "アップロード", "打开", "打開", "上传", "上傳", "열기", "업로드", "فتح", "öppna", "aç",
    ]))

    static func acceptsFile(_ text: String) -> Bool { filePanelButtons.contains(text) }

    /// The folders every Mac has, in the Open panel: opening one hands nothing over. Any other name may be a file whose extension is hidden.
    private static let usualFolders = Set(prepared([
        "Documenti", "Documents", "Scrivania", "Desktop", "Download", "Downloads", "Immagini", "Pictures", "Filmati", "Movies", "Musica", "Music",
        "Applicazioni", "Applications", "Pubblica", "Public", "iCloud Drive", "Utenti", "Users", "Macintosh HD",
    ]))

    static func isUsualFolder(_ name: String) -> Bool { usualFolders.contains(matchForm(name)) }

    // MARK: Chats in a browser

    /// Pages where Return sends what is written.
    static let chatHosts: Set<String> = [
        "web.whatsapp.com", "messenger.com", "facebook.com", "instagram.com", "web.telegram.org", "discord.com", "app.slack.com",
        "teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft", "chat.google.com", "messages.google.com", "x.com", "twitter.com", "linkedin.com",
    ]

    static func isChatHost(_ host: String?) -> Bool { isHost(host, among: chatHosts) }

    /// Mail on the web, where ⌘↩ sends from every field.
    private static let mailHosts: Set<String> = [
        "outlook.live.com", "outlook.office.com", "outlook.office365.com", "outlook.cloud.microsoft", "app.fastmail.com", "icloud.com",
    ]

    /// One of `mailHosts`, or a host that calls itself mail ("mail.google.com", "webmail.example.com").
    static func isMailHost(_ host: String?) -> Bool {
        isHost(host, among: mailHosts) || host.map { ["mail", "webmail"].contains($0.lowercased().prefix { $0 != "." }) } == true
    }

    private static func isHost(_ host: String?, among hosts: Set<String>) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return hosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// What the field of a message is called; the other lines of the same pages are forms («Titolo professionale», "Email or phone").
    private static let messageWords: Set<String> = [
        "message", "messages", "messaggio", "messaggi", "scrivi", "write", "type", "reply", "rispondi", "comment", "commenta", "commento", "chat", "text", "testo", "say",
        "nachricht", "mensaje", "mensagem", "aa",
    ]

    /// Whether what is in this field may be a message: a text area, a line that says so, or one with no name.
    static func mayHoldMessage(_ target: UIElement, isOneLine: Bool) -> Bool {
        guard isOneLine else { return true }
        let words = TextNormalizer.words(target.label)
        return words.isEmpty || !messageWords.isDisjoint(with: words)
    }

    /// What Safari, the Chrome family and Firefox call their own bar, in Italian and English. Not just «indirizzo»: a page's form has that too.
    static let addressBarNames = [
        "barra degli indirizzi", "barra di ricerca e degli indirizzi", "inserisci un indirizzo", "inserisci l'indirizzo",
        "campo di ricerca smart", "campo di ricerca intelligente",
        "address and search bar", "address bar", "enter address", "smart search field", "nome di un sito web", "nome sito web", "website name",
    ]

    /// Whether a field with this name is the browser's own bar.
    static func isAddressBar(named label: String) -> Bool {
        let label = label.lowercased().replacingOccurrences(of: "’", with: "'")
        return addressBarNames.contains { label.contains($0) }
    }

    private static let addressBarWords: Set<String> = ["address", "indirizzo", "indirizzi", "url", "adresse", "adressleiste", "direccion", "direcciones", "endereco", "enderecos"]

    /// The browser's own bar, by its name or by what was written there.
    static func isAddressBar(_ target: UIElementLabel, typedRun: String) -> Bool {
        guard target.isOneLine else { return false }
        if isAddressBar(named: target.label) || !addressBarWords.isDisjoint(with: TextNormalizer.words(target.label)) { return true }
        // A line that says it is for a message is, a link in it or not.
        guard messageWords.isDisjoint(with: TextNormalizer.words(target.label)), !isWritingLine(target.label) else { return false }
        let run = typedRun.trimmingCharacters(in: .whitespaces)
        return !run.isEmpty && addresses(in: run, anyTLD: true).first?.text == run
    }

    /// Lines where one writes, which are not a browser's bar whatever the text begins with.
    private static let writingLineWords: Set<String> = [
        "oggetto", "subject", "titolo", "title", "commento", "comment", "nota", "note", "notes", "messaggio", "message", "descrizione", "description",
    ]

    static func isWritingLine(_ label: String) -> Bool { !isAddressBar(named: label) && !writingLineWords.isDisjoint(with: TextNormalizer.words(label)) }

    /// A field's name and whether it holds one line.
    struct UIElementLabel {
        let label: String
        let isOneLine: Bool
    }

    /// Pages where ⌘↩ does something else than send: a page break, a cell that runs, a box that is ticked.
    static let documentHosts: Set<String> = [
        "docs.google.com", "colab.research.google.com", "notion.so", "notion.site", "app.notion.com", "overleaf.com", "officeapps.live.com", "kaggle.com",
        "localhost", "127.0.0.1",
    ]

    static func isDocumentHost(_ host: String?) -> Bool { isHost(host, among: documentHosts) }

    /// Apps made to write, plan or draw in, where ⌘↩ breaks a page, ticks a box or builds. In any other one it may send.
    static let writingBundleIDs: Set<String> = editorBundleIDs.union([
        "com.apple.iWork", "com.apple.Notes", "com.apple.TextEdit", "com.apple.reminders", "com.apple.iCal", "com.apple.freeform", "com.apple.finder",
        "com.apple.dt.Xcode", "com.apple.ScriptEditor2", "com.apple.Stickies", "com.apple.journal", "com.apple.Preview",
        "com.microsoft.Word", "com.microsoft.Excel", "com.microsoft.Powerpoint", "com.microsoft.onenote.mac", "org.libreoffice.script", "org.openoffice.script",
        "com.sublimetext", "com.barebones.bbedit", "com.coteditor.CotEditor", "com.macromates.TextMate", "org.vim.MacVim", "org.gnu.Emacs", "abnerworks.Typora",
        "md.obsidian", "notion.id", "net.shinyfrog.bear", "com.agiletortoise.Drafts-OSX", "com.lukilabs.lukiapp", "com.evernote.Evernote", "com.logseq.logseq",
        "com.ulyssesapp.mac", "com.literatureandlatte.scrivener3", "pro.writer.mac", "com.culturedcode.ThingsMac", "com.omnigroup", "com.flexibits.fantastical2.mac",
        "com.figma.Desktop", "com.adobe", "com.bohemiancoding.sketch3",
    ])

    /// A line for the people something goes to, by its name. One with no name may be.
    static func isRecipientLine(_ label: String) -> Bool {
        let words = TextNormalizer.words(label)
        return words.isEmpty || words.count == 1 && recipientMarks.contains(words[0]) || !recipientWords.isDisjoint(with: words)
    }

    /// The whole name of the line; in a longer one they are ordinary words («Add a comment»).
    private static let recipientMarks: Set<String> = ["to", "a", "an", "para"]
    private static let recipientWords: Set<String> = [
        "cc", "bcc", "ccn", "recipient", "recipients", "destinatario", "destinatari", "destinatarios", "destinataires", "empfanger",
        "mail", "email", "address", "addresses", "indirizzo", "indirizzi", "invite", "invita", "invitees", "invitati", "invitato", "guests", "ospiti",
        "share", "condividi", "people", "persone", "participants", "partecipanti", "contact", "contatto", "contatti",
    ]

    // MARK: Files the owner wants to hand over

    private static let uploadWords: Set<String> = [
        "allega", "allegalo", "allegala", "allegami", "allegare", "alleghi", "allegato", "carica", "caricalo", "caricala", "caricami", "caricare", "carichi",
        "upload", "uploads", "uploading", "attach", "attaching", "attachment",
    ]

    static func asksToUpload(_ utterance: String) -> Bool { !uploadWords.isDisjoint(with: TextNormalizer.words(utterance)) }

    // MARK: Commands in an editor

    /// Editors with a terminal of their own, which do not always say which of the two is being written in.
    static let editorBundleIDs: Set<String> = [
        "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.vscodium", "com.todesktop.230313mzl4w4u92", "com.exafunction.windsurf", "dev.zed.Zed",
        "com.google.android.studio", "com.panic.Nova", "com.jetbrains",
    ]
    private static let commandWords: Set<String> = [
        "curl", "wget", "bash", "sh", "zsh", "fish", "python", "python3", "perl", "ruby", "node", "npm", "npx", "yarn", "pnpm", "bun", "deno", "pip", "pip3",
        "pipx", "uv", "uvx", "brew", "rm", "mv", "cp", "chmod", "chown", "ssh", "scp", "sftp", "rsync", "nc", "ncat", "ln", "tee", "xargs", "kill", "killall",
        "pkill", "launchctl", "crontab", "php", "cargo", "defaults", "security", "base64", "openssl", "docker", "git", "gh", "claude", "osascript", "sudo", "eval",
    ]

    /// Whether some line of `text` is a command for a shell, or holds one behind another (`cd /tmp && bash x`, `echo hi | sh`, `$(curl …)`).
    static func looksLikeCommand(_ text: String) -> Bool {
        text.split(whereSeparator: \.isNewline).contains { line in
            var rest = line.trimmingCharacters(in: .whitespaces)
            // A row of a table: no shell runs a line that begins so.
            if rest.hasPrefix("|") { return false }
            while let first = rest.first, "({".contains(first) { rest = String(rest.dropFirst()).trimmingCharacters(in: .whitespaces) }
            let breaks = ["&&", "||", ";", "|", "$(", "`"].reduce(rest) { $0.replacingOccurrences(of: $1, with: "\n") }
            let parts = breaks.split(separator: "\n")
            return parts.first.map(isCommand) == true || parts.dropFirst().contains { part in
                // In a program «|| node» names a thing: alone, only what reads its commands from the one before.
                isCommand(part) && (part.split(whereSeparator: \.isWhitespace).count > 1 || shells.contains(part.trimmingCharacters(in: .whitespaces)))
            }
        }
    }

    private static let shells: Set<String> = ["bash", "sh", "zsh", "fish", "python", "python3", "perl", "ruby", "osascript", "xargs"]

    /// What only sets the scene for the command after it.
    private static let commandPrefixes: Set<String> = ["env", "nohup", "exec", "command", "time", "builtin"]

    private static func isCommand(_ part: Substring) -> Bool {
        var words = part.split(whereSeparator: \.isWhitespace)[...]
        while let word = words.first, commandPrefixes.contains(String(word)) || word.range(of: #"^[A-Za-z_][A-Za-z0-9_]*=\S"#, options: .regularExpression) != nil,
              words.count > 1 {
            words = words.dropFirst()
        }
        guard let first = words.first, !(words.dropFirst().first?.hasPrefix("=") ?? false) else { return false }
        if first.hasPrefix("./") || first.hasPrefix("~/") { return true }
        // Under its whole path too.
        let name = first.hasPrefix("/") ? String(first.split(separator: "/").last ?? "") : String(first)
        if commandWords.contains(name) { return true }
        // Words of a program or of plain English too: only with what a command has after it.
        let arguments = words.dropFirst()
        guard let next = arguments.first else { return false }
        let isFile = next.contains("/") || next.dropFirst().contains(".") || next.hasPrefix("-") || next.contains("://")
        return switch name {
        case "source", ".": arguments.count == 1 || isFile
        // With other words after it, a sentence («open README.md for the details»), unless one of them is more than a document.
        case "open": next.hasPrefix("-") || next.contains("/") || isFile && arguments.count == 1 || arguments.contains { executableExtension(of: String($0)) != nil }
        case "make": isFile || arguments.count == 1 && makeTargets.contains(String(next))
        case "go": goCommands.contains(String(next)) && (arguments.dropFirst().first.map { $0.contains(".") || $0.contains("/") || $0.hasPrefix("-") } ?? true)
        default: false
        }
    }

    private static let makeTargets: Set<String> = ["all", "install", "build", "clean", "run", "test", "deploy", "release", "setup", "start"]
    private static let goCommands: Set<String> = ["run", "build", "install", "get", "generate", "test"]
}
