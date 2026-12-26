// Confirmations in the CLI: a `Confermi? [s/N]` prompt (`Go ahead? [y/N]` in English) read from stdin. If stdin is not a terminal the
// answer is no. (The menu-bar app uses its own approval panel, where only a click on its button approves.)
import Darwin
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit

struct TerminalConfirmer: ConfirmationAsking {
    func confirm(_ request: ConfirmationRequest) async -> ConfirmationReply {
        guard isatty(STDIN_FILENO) == 1 else {
            CLI.printError(tr("conferma richiesta, ma l'ingresso non è un terminale: rispondo no",
                "approval needed, but the input isn’t a terminal: I’m answering no"))
            return .denied
        }
        // Labels and app names come from the screen: cleaned of escapes and control/format characters.
        let prompt = TerminalText.confirmationPrompt(request)
        // Drop type-ahead: only an answer typed after the prompt appears can approve.
        tcflush(STDIN_FILENO, TCIFLUSH)
        FileHandle.standardOutput.write(Data(prompt.utf8))
        let answer = await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            // readLine blocks: give it its own thread rather than a cooperative one.
            Thread.detachNewThread { continuation.resume(returning: readLine()) }
        }
        return Self.isYes(answer) ? .approved : .denied
    }

    static func isYes(_ answer: String?) -> Bool {
        guard let answer else { return false }
        return ["s", "si", "sì", "y", "yes"].contains(answer.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }
}
