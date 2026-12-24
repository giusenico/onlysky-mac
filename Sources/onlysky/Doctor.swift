// `onlysky doctor`: reports statuses only. It never triggers a permission prompt, never reads a secret
// value (Keychain: presence only) and always exits 0. Problems are lines starting with "MANCA:".
import ApplicationServices
import AVFoundation
import CoreGraphics
import Foundation
import OnlySkyKit
import OnlySkyPlatform

enum Doctor {
    struct Check {
        let name: String
        let ok: Bool
        let detail: String
    }

    static func run() {
        print("OnlySky doctor")
        print("")
        print("Sistema")
        print("  macOS    \(ProcessInfo.processInfo.operatingSystemVersionString)")
        print("  Chip     \(sysctlString("machdep.cpu.brand_string") ?? "sconosciuto")")
        print("  Memoria  \(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) GB")
        print("")
        print("Permessi (stato del processo che esegue questo comando, non di OnlySky.app)")
        report([accessibility(), screenRecording(), microphone()])
        print("")
        print("Chiave")
        report([apiKey()])
        print("")
        print("Strumenti")
        report([claudeOnPath()])
        print("")
        print("Impostazioni dell'app usate da `onlysky run` (\(SharedSettings.domain))")
        let settings = SharedSettings.loadAppSettings()
        for line in settings.summary + settings.effectiveLines { print("  \(line)") }
    }

    private static func report(_ checks: [Check]) {
        for check in checks {
            print(check.ok ? "  OK     \(check.name) — \(check.detail)" : "MANCA: \(check.name) — \(check.detail)")
        }
    }

    // MARK: - Permissions (read-only status calls, none of them prompts)

    static func accessibility() -> Check {
        // AXIsProcessTrusted, not AXIsProcessTrustedWithOptions: the latter can show the prompt.
        AXIsProcessTrusted()
            ? Check(name: "Accessibilità", ok: true, detail: "concessa")
            : Check(name: "Accessibilità", ok: false, detail: "non concessa (Impostazioni di Sistema › Privacy e sicurezza › Accessibilità)")
    }

    static func screenRecording() -> Check {
        // Preflight only; CGRequestScreenCaptureAccess would prompt.
        CGPreflightScreenCaptureAccess()
            ? Check(name: "Registrazione schermo", ok: true, detail: "concessa")
            : Check(name: "Registrazione schermo", ok: false, detail: "non concessa (Impostazioni di Sistema › Privacy e sicurezza › Registrazione schermo)")
    }

    static func microphone() -> Check {
        // authorizationStatus only; requestAccess would prompt.
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return Check(name: "Microfono", ok: true, detail: "concesso")
        case .notDetermined:
            return Check(name: "Microfono", ok: false, detail: "non ancora richiesto (lo chiederà OnlySky.app)")
        case .denied:
            return Check(name: "Microfono", ok: false, detail: "negato (Impostazioni di Sistema › Privacy e sicurezza › Microfono)")
        case .restricted:
            return Check(name: "Microfono", ok: false, detail: "limitato da un profilo o da Tempo di utilizzo")
        @unknown default:
            return Check(name: "Microfono", ok: false, detail: "stato sconosciuto")
        }
    }

    // MARK: - Keychain (presence only)

    static func apiKey() -> Check {
        let name = "Chiave API Anthropic nel Portachiavi"
        // `contains` asks for attributes only, never the value: no Keychain access prompt.
        return KeychainStore().contains(LiveComposition.apiKeyName)
            ? Check(name: name, ok: true, detail: "presente")
            : Check(name: name, ok: false, detail: "assente (inseriscila con `onlysky key set` nel tuo terminale)")
    }

    // MARK: - Tools

    static func claudeOnPath() -> Check {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        for directory in path.split(separator: ":") where !directory.isEmpty {
            let candidate = (String(directory) as NSString).appendingPathComponent("claude")
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return Check(name: "claude nel PATH", ok: true, detail: candidate)
            }
        }
        return Check(name: "claude nel PATH", ok: false, detail: "non trovato (serve solo per i compiti lunghi in background)")
    }

    // MARK: - Helpers

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
    }
}
