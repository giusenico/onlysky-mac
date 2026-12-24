// `onlysky ax dump`: the element table of the frontmost window, in the rows the executor's prompt uses.
// Never triggers a permission prompt.
import ApplicationServices
import Foundation
import OnlySkyContract
import OnlySkyKit
import OnlySkyModels
import OnlySkyPlatform

enum AXDumpCommand {
    static let usage = "uso: onlysky ax dump"
    static let maxElements = 150

    static func run(_ arguments: [String]) -> Never {
        guard arguments == ["dump"] else { CLI.usageError(usage) }
        // AXIsProcessTrusted is check-only (AXIsProcessTrustedWithOptions could prompt).
        guard AXIsProcessTrusted() else {
            CLI.printError("""
            Accessibilità non concessa al processo che esegue questo comando (il tuo terminale):
              Impostazioni di Sistema › Privacy e sicurezza › Accessibilità
            Nessuna richiesta di permesso è stata mostrata.
            """)
            exit(1)
        }
        CLI.runAsync {
            do {
                let policy = SharedSettings.loadAppSettings().policy
                let snapshot = try await LiveComposition.makeReader(policy: policy).snapshot(maxElements: maxElements)
                // An excluded app (password manager, Keychain Access, OnlySky…): nothing of it is printed.
                if let refusal = TerminalText.axDumpRefusal(bundleID: snapshot.bundleID, policy: policy) {
                    CLI.printError(refusal)
                    return 1
                }
                print("app: \(TerminalText.clean(snapshot.appName)) (\(TerminalText.clean(snapshot.bundleID)))")
                print("finestra: \(snapshot.windowTitle.map { TerminalText.clean($0) } ?? "nessuna")")
                print("elementi: \(snapshot.elements.count)")
                let table = PromptBuilder.elementTable(snapshot)
                    .split(separator: "\n", omittingEmptySubsequences: false)
                    .map { TerminalText.clean(String($0), maxLength: 600) }
                    .joined(separator: "\n")
                print(table.isEmpty ? "(nessun elemento)" : table)
                return 0
            } catch {
                CLI.printError("lettura dell'albero Accessibilità non riuscita: \(error.localizedDescription)")
                return 1
            }
        }
    }
}
