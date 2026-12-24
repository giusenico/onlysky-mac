// onlysky — command-line shell over OnlySkyKit.
import Foundation
import OnlySkyContract
import OnlySkyKit

// Before anything is written: every text follows it (the globals of this file are set in order).
AppLanguage.use(LanguageSettings.loadAppSettings().interface())

let usage = tr("""
    uso: onlysky <comando>

    comandi:
      doctor               controlla sistema, permessi, chiave e strumenti (non chiede nulla, non cambia nulla)
      run "<frase>" [--act] esegue una frase come testo; senza --act è la Guida (ti mostra come fare, non tocca nulla)
      ax dump              stampa la tabella degli elementi della finestra in primo piano
      bench ttft [--model <id>] [--samples <n>]
                           misura il tempo al primo token (richiede la chiave; richieste reali a pagamento)
      bench journal [--days <n>]
                           riepilogo per livello dal diario locale (tempi e costo; nessuna rete)
      key set              salva la chiave API nel Portachiavi (digitazione nascosta)
      key status           dice se la chiave è presente
    """, """
    usage: onlysky <command>

    commands:
      doctor               checks the system, permissions, key and tools (asks for nothing, changes nothing)
      run "<sentence>" [--act]
                           runs a sentence as text; without --act it’s Guide (it shows you how and touches nothing)
      ax dump              prints the table of elements in the front window
      bench ttft [--model <id>] [--samples <n>]
                           measures the time to first token (needs the key; real requests, billed)
      bench journal [--days <n>]
                           summary by level from the local journal (times and cost; no network)
      key set              saves the API key in the Keychain (hidden typing)
      key status           says whether the key is there
    """)

let arguments = Array(CommandLine.arguments.dropFirst())
let rest = Array(arguments.dropFirst())

switch arguments.first {
case "doctor":
    Doctor.run()
    exit(0)
case "run":
    RunCommand.run(rest)
case "ax":
    AXDumpCommand.run(rest)
case "bench":
    BenchCommand.run(rest)
case "key":
    KeyCommand.run(rest)
case nil, "help", "-h", "--help":
    print(usage)
    exit(0)
case let command?:
    FileHandle.standardError.write(Data(tr("onlysky: comando sconosciuto '\(command)'\n\n\(usage)\n", "onlysky: unknown command '\(command)'\n\n\(usage)\n").utf8))
    exit(64)
}
