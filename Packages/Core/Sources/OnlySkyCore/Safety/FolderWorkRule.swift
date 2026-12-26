// OnlySkyCore — the gate's rule for a task in the background that works in a folder of the owner's. The folders where it never does are not even
// `NamedFolder`s (`FolderMention.forbidden`).
import OnlySkyContract

extension SafetyGate {
    /// Asks once, naming them all: the owner's files are read by a program that is not OnlySky, and then moved. `approved`: the folders the owner has
    /// approved in this session with a click; the approval holds for what is inside them too. `leaving`: what they want left alone there; the question
    /// names it, and that yes is for this time only.
    public func decideWork(in folders: [NamedFolder], leaving: [String] = [], approved: Set<NamedFolder>) -> GateDecision {
        let asked = Self.toApprove(folders, approved: approved)
        guard !asked.isEmpty else { return .allow }
        let several = asked.count > 1
        let title = Self.folderWorkTitle(Self.folderNames(asked), leaving: Self.leftAlone(leaving), several: several)
        return .confirm(.folderWork, "\(title) \(Self.folderWorkTerms(several: several, once: !leaving.isEmpty))")
    }

    public static func toApprove(_ folders: [NamedFolder], approved: Set<NamedFolder>) -> [NamedFolder] {
        folders.filter { folder in !approved.contains { $0.holds(folder) } }
    }

    /// «Download, Scrivania e Documenti».
    public static func folderNames(_ folders: [NamedFolder]) -> String {
        listed(folders.map(\.name))
    }

    /// ««Banca» e «pdf»», each once. A name or a list too long to be read is cut, and shows it.
    public static func leftAlone(_ names: [String]) -> String {
        var quoted: [String] = []
        for name in names {
            let line = name.split(whereSeparator: \.isNewline).joined(separator: " ")
            let short = line.count > 40 ? line.prefix(39) + "…" : line
            let said = tr("«\(short)»", "“\(short)”")
            if !quoted.contains(said) { quoted.append(said) }
        }
        guard quoted.count > 4 else { return listed(quoted) }
        return listed(Array(quoted.prefix(3)) + [tr("altri \(quoted.count - 3)", "\(quoted.count - 3) more")])
    }

    private static func listed(_ names: [String]) -> String {
        names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + tr(" e ", " and ") + names[names.count - 1]
    }

    /// `leaving`: as `leftAlone` gives it.
    public static func folderWorkTitle(_ names: String, leaving: String = "", several: Bool) -> String {
        let but = leaving.isEmpty ? "" : tr(", tutto tranne \(leaving)", ", all but \(leaving)")
        return several ? tr("Lavorare nelle cartelle \(names)\(but)?", "Work in the \(names) folders\(but)?") : tr("Lavorare nella cartella \(names)\(but)?", "Work in the \(names) folder\(but)?")
    }

    /// What a task wrote opens with the owner's own app, at their word, only when it is text, a table or a picture: nothing that does something when it
    /// is opened (a script, a page, an app). The rest is shown in the Finder, and they open it themselves.
    public static func opensFile(named name: String) -> Bool {
        guard let dot = name.lastIndex(of: ".") else { return false }
        return stillFiles.contains(name[name.index(after: dot)...].lowercased())
    }

    private static let stillFiles: Set<String> = ["txt", "md", "markdown", "csv", "tsv", "rtf", "pdf", "png", "jpg", "jpeg", "gif", "heic", "tif", "tiff", "webp"]

    /// What the click allows there, and for how long.
    public static func folderWorkTerms(several: Bool, once: Bool) -> String {
        let work = tr("Legge i file e li sposta o rinomina; non ne cancella e non ne modifica.", "It reads the files and moves or renames them; it doesn’t delete or change any.")
        let how = once ? tr("Può crearne di nuovi lì dentro, e il sì vale solo per questa volta.", "It can make new ones in there, and your yes is for this time only.")
            : several ? tr("Può crearne di nuovi lì dentro, e il sì vale per queste cartelle e quello che contengono finché OnlySky è aperto.",
                           "It can make new ones in there, and your yes covers these folders and what’s inside them as long as OnlySky is open.")
            : tr("Può crearne di nuovi lì dentro, e il sì vale per questa cartella e quello che contiene finché OnlySky è aperto.",
                 "It can make new ones in there, and your yes covers this folder and what’s inside it as long as OnlySky is open.")
        return "\(work) \(how)"
    }
}
