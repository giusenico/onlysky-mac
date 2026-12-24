// `onlysky key set` / `onlysky key status`. The key is read from stdin with echo off, stored in the
// Keychain and never printed, logged or accepted as an argument.
import Darwin
import Foundation
import OnlySkyKit
import OnlySkyPlatform

enum KeyCommand {
    static let usage = """
    uso: onlysky key set      inserisci la chiave API (digitazione nascosta, non come argomento)
         onlysky key status   dice solo se la chiave è nel Portachiavi
    """

    static func run(_ arguments: [String]) -> Never {
        switch arguments {
        case ["set"]: set()
        case ["status"]: status()
        default: CLI.usageError(usage)
        }
    }

    private static func status() -> Never {
        // `contains` asks for attributes only: no Keychain access prompt, no value read.
        if KeychainStore().contains(LiveComposition.apiKeyName) {
            print("chiave API: presente nel Portachiavi")
        } else {
            print("chiave API: assente (inseriscila con `onlysky key set`)")
        }
        exit(0)
    }

    private static func set() -> Never {
        let line: String?
        if isatty(STDIN_FILENO) == 1 {
            guard canHideTyping() else {
                CLI.printError("non riesco a nascondere la digitazione in questo terminale: per sicurezza non leggo la chiave")
                exit(1)
            }
            line = readHidden(prompt: "Incolla la chiave API di Anthropic e premi Invio (non verrà mostrata): ")
        } else {
            // A pipe or a file: nothing is echoed anywhere.
            line = readLine()
        }
        guard let line else {
            CLI.printError("nessuna chiave ricevuta: nulla è stato salvato")
            exit(1)
        }
        let key = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            CLI.printError("chiave vuota: nulla è stato salvato")
            exit(1)
        }
        do {
            try KeychainStore().write(LiveComposition.apiKeyName, value: key)
        } catch {
            // KeychainError carries the operation and OSStatus only, never the value.
            CLI.printError("salvataggio non riuscito: \(error.localizedDescription)")
            exit(1)
        }
        print("chiave salvata nel Portachiavi (servizio \(KeychainStore.defaultService))")
        exit(0)
    }

    // MARK: - Hidden input

    /// `readpassphrase` turns echo off on `/dev/tty`, but reads with echo if it cannot get the terminal's
    /// attributes: check that first, and refuse rather than echo the key.
    private static func canHideTyping() -> Bool {
        let tty = open("/dev/tty", O_RDWR | O_CLOEXEC)
        guard tty >= 0 else { return false }
        defer { close(tty) }
        var attributes = termios()
        return tcgetattr(tty, &attributes) == 0
    }

    /// One line from the terminal with echo off. `readpassphrase(3)` restores the terminal on signals
    /// (Ctrl-C included); the buffer is wiped after use.
    private static func readHidden(prompt: String) -> String? {
        let size = 1_024
        var buffer = [CChar](repeating: 0, count: size)
        defer { _ = memset_s(&buffer, size, 0, size) }
        let read = buffer.withUnsafeMutableBufferPointer { pointer -> Bool in
            readpassphrase(prompt, pointer.baseAddress, size, Int32(RPP_REQUIRE_TTY)) != nil
        }
        guard read else { return nil }
        return buffer.withUnsafeBufferPointer { pointer in
            String(cString: pointer.baseAddress!)
        }
    }
}
