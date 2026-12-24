// `onlysky doctor`: reports statuses only. It never triggers a permission prompt, never reads a secret
// value (Keychain: presence only) and always exits 0. Problems are lines starting with "MANCA:" ("MISSING:" in English).
import ApplicationServices
import AVFoundation
import CoreGraphics
import Foundation
import OnlySkyContract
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
        print(tr("Sistema", "System"))
        print("  macOS    \(ProcessInfo.processInfo.operatingSystemVersionString)")
        print(tr("  Chip     \(sysctlString("machdep.cpu.brand_string") ?? "sconosciuto")",
            "  Chip     \(sysctlString("machdep.cpu.brand_string") ?? "unknown")"))
        print(tr("  Memoria  \(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) GB",
            "  Memory   \(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) GB"))
        print("")
        print(tr("Permessi (stato del processo che esegue questo comando, non di OnlySky.app)",
            "Permissions (of the process running this command, not of OnlySky.app)"))
        report([accessibility(), screenRecording(), microphone()])
        print("")
        print(tr("Chiave", "Key"))
        report([apiKey()])
        print("")
        print(tr("Strumenti", "Tools"))
        report([claudeOnPath()])
        print("")
        print(tr("Impostazioni dell'app usate da `onlysky run` (\(SharedSettings.domain))",
            "The app’s settings used by `onlysky run` (\(SharedSettings.domain))"))
        let settings = SharedSettings.loadAppSettings()
        for line in settings.summary + settings.effectiveLines + LanguageSettings.loadAppSettings().effectiveLines() { print("  \(line)") }
    }

    private static func report(_ checks: [Check]) {
        for check in checks {
            print((check.ok ? "  OK     " : tr("MANCA: ", "MISSING: ")) + "\(check.name) — \(check.detail)")
        }
    }

    // MARK: - Permissions (read-only status calls, none of them prompts)

    static func accessibility() -> Check {
        // AXIsProcessTrusted, not AXIsProcessTrustedWithOptions: the latter can show the prompt.
        let ok = AXIsProcessTrusted()
        return Check(name: tr("Accessibilità", "Accessibility"), ok: ok, detail: ok ? tr("concessa", "granted") : tr(
            "non concessa (Impostazioni di Sistema › Privacy e sicurezza › Accessibilità)", "not granted (System Settings › Privacy & Security › Accessibility)"))
    }

    static func screenRecording() -> Check {
        // Preflight only; CGRequestScreenCaptureAccess would prompt.
        let ok = CGPreflightScreenCaptureAccess()
        return Check(name: tr("Registrazione schermo", "Screen Recording"), ok: ok, detail: ok ? tr("concessa", "granted") : tr(
            "non concessa (Impostazioni di Sistema › Privacy e sicurezza › Registrazione schermo)",
            "not granted (System Settings › Privacy & Security › Screen & System Audio Recording)"))
    }

    static func microphone() -> Check {
        // authorizationStatus only; requestAccess would prompt.
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        let detail = switch status {
        case .authorized: tr("concesso", "granted")
        case .notDetermined: tr("non ancora richiesto (lo chiederà OnlySky.app)", "not requested yet (OnlySky.app will ask for it)")
        case .denied:
            tr("negato (Impostazioni di Sistema › Privacy e sicurezza › Microfono)", "denied (System Settings › Privacy & Security › Microphone)")
        case .restricted: tr("limitato da un profilo o da Tempo di utilizzo", "restricted by a profile or by Screen Time")
        @unknown default: tr("stato sconosciuto", "unknown status")
        }
        return Check(name: tr("Microfono", "Microphone"), ok: status == .authorized, detail: detail)
    }

    // MARK: - Keychain (presence only)

    static func apiKey() -> Check {
        let name = tr("Chiave API Anthropic nel Portachiavi", "Anthropic API key in the Keychain")
        // `contains` asks for attributes only, never the value: no Keychain access prompt.
        return KeychainStore().contains(LiveComposition.apiKeyName)
            ? Check(name: name, ok: true, detail: tr("presente", "present"))
            : Check(name: name, ok: false, detail: tr(
                "assente (inseriscila con `onlysky key set` nel tuo terminale)", "missing (add it with `onlysky key set` in your terminal)"))
    }

    // MARK: - Tools

    static func claudeOnPath() -> Check {
        let name = tr("claude nel PATH", "claude in the PATH")
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        for directory in path.split(separator: ":") where !directory.isEmpty {
            let candidate = (String(directory) as NSString).appendingPathComponent("claude")
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return Check(name: name, ok: true, detail: candidate)
            }
        }
        return Check(name: name, ok: false, detail: tr(
            "non trovato (serve solo per i compiti lunghi in background)", "not found (only needed for long background tasks)"))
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
