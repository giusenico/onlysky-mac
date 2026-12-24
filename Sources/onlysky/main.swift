// onlysky — command-line shell over OnlySkyKit.
import Foundation

let usage = """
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
"""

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
    FileHandle.standardError.write(Data("onlysky: comando sconosciuto '\(command)'\n\n\(usage)\n".utf8))
    exit(64)
}
