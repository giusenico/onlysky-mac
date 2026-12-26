// The gate's rule for a task in a folder of the owner's.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

@Suite("The gate, for work in a folder of the owner's")
struct FolderWorkGateTests {
    private let vacation = NamedFolder(.documents, ["Vacanze"])

    @Test("asked the first time, in both profiles, saying what will be done there", arguments: SafetyProfile.allCases)
    func asked(_ profile: SafetyProfile) {
        let gate = SafetyGate(policy: SafetyPolicy(profile: profile))
        let decision = gate.decideWork(in: [vacation], approved: [])
        #expect(decision.verdict == .confirm("Lavorare nella cartella Documenti/Vacanze? Legge i file e li sposta o rinomina; non ne cancella e non ne modifica. Può crearne di nuovi lì dentro, e il sì vale per questa cartella e quello che contiene finché OnlySky è aperto."))
        #expect(decision.reasonCode == "folder_work")
        let english = AppLanguage.$forced.withValue(.english) { gate.decideWork(in: [vacation], approved: []) }
        #expect(english.verdict == .confirm("Work in the Documents/Vacanze folder? It reads the files and moves or renames them; it doesn’t delete or change any. It can make new ones in there, and your yes covers this folder and what’s inside it as long as OnlySky is open."))
    }

    @Test("what is to be left alone is named, and that yes is for once")
    func leaving() {
        let gate = SafetyGate()
        let terms = "Legge i file e li sposta o rinomina; non ne cancella e non ne modifica. Può crearne di nuovi lì dentro, e il sì vale solo per questa volta."
        #expect(gate.decideWork(in: [NamedFolder(.documents)], leaving: ["Banca"], approved: []).verdict == .confirm("Lavorare nella cartella Documenti, tutto tranne «Banca»? \(terms)"))
        #expect(gate.decideWork(in: [NamedFolder(.documents), NamedFolder(.downloads)], leaving: ["Banca", "pdf"], approved: []).verdict
            == .confirm("Lavorare nelle cartelle Documenti e Download, tutto tranne «Banca» e «pdf»? \(terms)"))
        // The whole folder was approved: less than that is, too.
        #expect(gate.decideWork(in: [NamedFolder(.documents)], leaving: ["Banca"], approved: [NamedFolder(.documents)]).verdict == .allow)
        #expect(SafetyGate.leftAlone(["a", "b", "c", "d", "e", "f"]) == "«a», «b», «c» e altri 3")
        #expect(SafetyGate.leftAlone(["pdf", "pdf", "a\nb", String(repeating: "x", count: 60)]) == "«pdf», «a b» e «\(String(repeating: "x", count: 39))…»")
        let english = AppLanguage.$forced.withValue(.english) { gate.decideWork(in: [NamedFolder(.documents)], leaving: ["Banca"], approved: []) }
        #expect(english.verdict == .confirm("Work in the Documents folder, all but “Banca”? It reads the files and moves or renames them; it doesn’t delete or change any. It can make new ones in there, and your yes is for this time only."))
    }

    @Test("what a task wrote opens only when opening it does nothing else")
    func opensFiles() {
        for name in ["a.txt", "Note/Riassunto.MD", "conti.csv", "foto.jpeg", "x.sh.txt"] { #expect(SafetyGate.opensFile(named: name), "\(name)") }
        for name in ["a.command", "a.txt.command", "a.sh", "a.py", "pagina.html", "a.svg", "a.webloc", "a.terminal", "a.app", "a.scpt", "a.js", "Makefile", "txt", ".txt/a", "a.", ""] {
            #expect(!SafetyGate.opensFile(named: name), "\(name)")
        }
    }

    @Test("several are asked about together, and only those not approved yet")
    func several() {
        let gate = SafetyGate()
        let (both, one) = (SafetyGate.folderWorkTerms(several: true, once: false), SafetyGate.folderWorkTerms(several: false, once: false))
        #expect(gate.decideWork(in: [NamedFolder(.downloads), vacation], approved: []).verdict == .confirm("Lavorare nelle cartelle Download e Documenti/Vacanze? \(both)"))
        #expect(gate.decideWork(in: [NamedFolder(.downloads), vacation], approved: [vacation]).verdict == .confirm("Lavorare nella cartella Download? \(one)"))
        #expect(gate.decideWork(in: [NamedFolder(.downloads), vacation], approved: [vacation, NamedFolder(.downloads)]).verdict == .allow)
        let english = AppLanguage.$forced.withValue(.english) { gate.decideWork(in: [NamedFolder(.downloads), NamedFolder(.desktop), vacation], approved: []) }
        #expect(english.verdict == .confirm("Work in the Downloads, Desktop and Documents/Vacanze folders? It reads the files and moves or renames them; it doesn’t delete or change any. It can make new ones in there, and your yes covers these folders and what’s inside them as long as OnlySky is open."))
    }

    @Test("approved once, it holds for that folder and what is inside it, never for the one around it or beside it")
    func approved() {
        let gate = SafetyGate()
        #expect(gate.decideWork(in: [vacation], approved: [vacation]).verdict == .allow)
        #expect(gate.decideWork(in: [NamedFolder(.documents, ["Vacanze", "2024"])], approved: [vacation]).verdict == .allow)
        for other in [NamedFolder(.documents), NamedFolder(.documents, ["Lavoro"]), NamedFolder(.downloads, ["Vacanze"])] {
            #expect(gate.decideWork(in: [other], approved: [vacation]).reasonCode == "folder_work")
        }
    }
}
