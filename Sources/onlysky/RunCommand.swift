// `onlysky run "<frase>" [--act]`: one text turn, one Italian line per event. Dry-run («Guida») by default.
import ApplicationServices
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit

enum RunCommand {
    static let usage = "uso: onlysky run \"<frase>\" [--act]"

    static func run(_ arguments: [String]) -> Never {
        var act = false
        var words: [String] = []
        for argument in arguments {
            if argument == "--act" {
                act = true
            } else if argument.hasPrefix("--") {
                CLI.usageError("opzione sconosciuta '\(argument)'\n\(usage)")
            } else {
                words.append(argument)
            }
        }
        let phrase = words.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phrase.isEmpty else { CLI.usageError(usage) }

        // Check-only (AXIsProcessTrusted never prompts): without Accessibility nothing could act anyway.
        if act, !AXIsProcessTrusted() {
            CLI.printError("""
            --act richiede il permesso Accessibilità per il processo che esegue questo comando (il tuo terminale):
              Impostazioni di Sistema › Privacy e sicurezza › Accessibilità
            Per attendere l'assestamento dello schermo serve anche Registrazione schermo (stesso pannello).
            Nessuna richiesta di permesso è stata mostrata. Senza --act il comando gira in modalità Guida (non tocca nulla).
            """)
            exit(1)
        }

        let mode: ExecutionMode = act ? .act : .dryRun
        CLI.runAsync {
            // The owner's app settings (excluded and sensitive apps, run limits, monthly cap), never the mode.
            let settings = SharedSettings.loadAppSettings()
            var composition = LiveComposition.makeDependencies(confirmer: TerminalConfirmer(), policy: settings.policy)
            composition.dependencies.monthlyCapUSD = settings.monthlyCapUSD
            // Replies are printed; they are also spoken only when the owner turned that on in the app.
            composition.dependencies.spokenReplies = settings.spokenReplies
            print("profilo di sicurezza: \(SharedSettings.describe(settings.safetyProfile))")
            print(mode == .act
                ? "modalità: agisci (azioni reali; Esc due volte o mouse/tastiera fermano l'esecuzione)"
                : "modalità: Guida (ti mostro come fare, non tocco nulla; usa --act per agire)")
            if mode == .dryRun {
                // The input monitor runs only with --act (no new permission for a dry run): a guided step here
                // ends by its timeout (`SessionTiming.guidanceWaitTimeoutMs`) or Ctrl-C, never by a click.
                print("nota: dal terminale la Guida non vede i tuoi clic: ogni passo indicato aspetta al massimo 45 secondi (Ctrl-C per fermare)")
            }
            // From a presence check only (attributes, no secret read, no Keychain dialog): the key itself is
            // read at the first model request, so a turn that needs no model (the dry run of «scorri giù»)
            // never reads it. A key that cannot be read is reported by that request.
            switch composition.keyStatus {
            case .present:
                break
            case .absent:
                print("nota: chiave API assente — funzionano solo comandi istantanei e clic per etichetta (aggiungila con `onlysky key set`)")
            case .unreadable(let message):
                print("nota: chiave API non leggibile (\(message)) — funzionano solo comandi istantanei e clic per etichetta")
            }

            let session = Session(deps: composition.dependencies, mode: mode, limits: settings.limits)
            if mode == .act {
                // Double Escape and real input are the kill switch: never act without them. The voice model
                // is not loaded by the CLI.
                do {
                    try session.start(preparingVoice: false)
                } catch {
                    CLI.printError("""
                    --act non parte: non riesco ad avviare il controllo di Esc due volte e di mouse/tastiera \
                    (\(error.localizedDescription)).
                    Serve anche il permesso Monitoraggio input per il tuo terminale:
                      Impostazioni di Sistema › Privacy e sicurezza › Monitoraggio input
                    Nessuna azione è stata eseguita.
                    """)
                    return 1
                }
            }
            // A background task (act mode) outlives the turn: the command waits for its result. Ctrl-C (or
            // SIGTERM, SIGHUP) stops the session first, so the task's process group is terminated before
            // exiting, and waits for the group to be gone (the runner's SIGKILL fallback lives in this process).
            return await CommandLineTurn.run(
                phrase, on: session, mode: mode, interrupts: InterruptSignals.stream(), children: .ofThisProcess
            ) { line in
                print(line)
            }
        }
    }
}

/// SIGINT, SIGTERM and SIGHUP (the terminal closed) as a stream: their default action (exiting at once) is
/// replaced by a stop of the session (`CommandLineTurn`).
enum InterruptSignals {
    static let numbers = [SIGINT, SIGTERM, SIGHUP]

    static func stream() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
        let sources = numbers.map { number -> DispatchSourceSignal in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { continuation.yield() }
            source.resume()
            return source
        }
        continuation.onTermination = { _ in sources.forEach { $0.cancel() } }
        return stream
    }
}

extension ChildProcessGroups {
    /// The process groups of this process's children (the background task's `claude` leads its own group),
    /// probed with signal 0, which delivers nothing.
    static let ofThisProcess = ChildProcessGroups(
        list: {
            var pids = [pid_t](repeating: 0, count: 256)
            let count = pids.withUnsafeMutableBytes { buffer in
                proc_listchildpids(getpid(), buffer.baseAddress, Int32(buffer.count))
            }
            guard count > 0 else { return [] }
            let own = getpgrp()
            let groups = pids.prefix(Int(count)).map { getpgid($0) }.filter { $0 > 1 && $0 != own }
            return Array(Set(groups))
        },
        isAlive: { group in
            guard group > 1, group != getpgrp() else { return false }
            return kill(-group, 0) == 0 || errno == EPERM
        }
    )
}
