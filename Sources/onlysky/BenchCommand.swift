// `onlysky bench ttft [--model …] [--samples N]`: time to first token with the cached executor prefix. Needs the API key; real requests, real (small) cost.
// `onlysky bench journal [--days N]`: the per-route report from the local journal; no network, no cost.
import Foundation
import OnlySkyContract
import OnlySkyKit
import OnlySkyModels
import OnlySkyPlatform

enum BenchCommand {
    static var usage: String {
        tr("""
        uso: onlysky bench ttft [--model <id>] [--samples <n>]   (predefiniti: claude-haiku-5-5, 5)
             onlysky bench journal [--days <n>]                   (predefinito: 7)
        """, """
        usage: onlysky bench ttft [--model <id>] [--samples <n>]   (defaults: claude-haiku-5-5, 5)
               onlysky bench journal [--days <n>]                   (default: 7)
        """)
    }

    static func run(_ arguments: [String]) -> Never {
        if arguments.first == "journal" { journal(Array(arguments.dropFirst())) }
        guard arguments.first == "ttft" else { CLI.usageError(usage) }
        var model = "claude-haiku-5-5"
        var samples = 5
        var rest = arguments.dropFirst()[...]
        while let option = rest.popFirst() {
            switch option {
            case "--model":
                guard let value = rest.popFirst(), !value.isEmpty else { CLI.usageError(usage) }
                model = value
            case "--samples":
                guard let value = rest.popFirst(), let count = Int(value), (1...50).contains(count) else {
                    CLI.usageError(tr("--samples vuole un numero da 1 a 50\n\(usage)", "--samples takes a number from 1 to 50\n\(usage)"))
                }
                samples = count
            default:
                CLI.usageError(tr("opzione sconosciuta '\(option)'\n\(usage)", "unknown option '\(option)'\n\(usage)"))
            }
        }

        let chosenModel = model
        let sampleCount = samples
        CLI.runAsync {
            let meter = CostMeter()
            let services = LiveComposition.modelServices(secrets: KeychainStore(), costMeter: meter)
            guard let client = services.client else {
                CLI.printError(ModelErrorText.missingKey)
                return 1
            }
            // The bench spends API credit like any turn: refused at the monthly cap, and added to the ledger.
            let capUSD = SharedSettings.loadAppSettings().monthlyCapUSD
            if let refusal = LiveComposition.liveMonthlySpend(capUSD: capUSD).refusal {
                CLI.printError(refusal)
                return 1
            }
            defer {
                if let note = LiveComposition.recordLiveMonthlySpend(meter.totalUSD, capUSD: capUSD) { print(note) }
            }
            print(tr("misuro il tempo al primo token: \(chosenModel), \(sampleCount) richieste in sequenza…",
                "measuring the time to first token: \(chosenModel), \(sampleCount) requests in a row…"))
            do {
                let result = try await TTFTBench(client: client).run(model: chosenModel, samples: sampleCount)
                print(tr("mediana: \(format(result.p50)) ms", "median:  \(format(result.p50)) ms"))
                print("p95:     \(format(result.p95)) ms")
                print(tr("costo:   $\(String(format: "%.4f", meter.totalUSD))", "cost:    $\(String(format: "%.4f", meter.totalUSD))"))
                return 0
            } catch TTFTBenchError.noTextReceived {
                CLI.printError(tr("bench non riuscito: una risposta è arrivata senza testo (rifiuto o token esauriti)",
                    "the bench failed: a response arrived with no text (a refusal, or it ran out of tokens)"))
                return 1
            } catch {
                CLI.printError(tr("bench non riuscito: \(ModelErrorText.message(for: error))",
                    "the bench failed: \(ModelErrorText.message(for: error))"))
                return 1
            }
        }
    }

    private static func format(_ milliseconds: Double) -> String {
        String(format: "%.0f", milliseconds)
    }

    /// Reads the journal files of the last `--days` days and prints the per-route clocks and cost.
    private static func journal(_ arguments: [String]) -> Never {
        var days = 7
        var rest = arguments[...]
        while let option = rest.popFirst() {
            switch option {
            case "--days":
                guard let value = rest.popFirst(), let count = Int(value), (1...365).contains(count) else {
                    CLI.usageError(tr("--days vuole un numero da 1 a 365\n\(usage)", "--days takes a number from 1 to 365\n\(usage)"))
                }
                days = count
            default:
                CLI.usageError(tr("opzione sconosciuta '\(option)'\n\(usage)", "unknown option '\(option)'\n\(usage)"))
            }
        }
        let report = JournalReport.load(days: days)
        for line in report.rendered(days: days) { print(line) }
        exit(0)
    }
}
