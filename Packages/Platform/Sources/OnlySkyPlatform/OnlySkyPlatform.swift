// OnlySkyPlatform — macOS adapters (Accessibility, input, capture, microphone, Keychain).
//
// Layout: every decision lives in a pure, internal type tested with fakes (element collection, stale
// target rule, key map, input interpretation, app name resolution, frame comparison, …). The public
// types are thin adapters that feed those pure types with real system data.
import Foundation
import OnlySkyContract

/// Errors thrown by the platform adapters. Messages are in the interface's language and never contain secret values.
public enum PlatformError: Error, Equatable, LocalizedError, Sendable {
    /// A macOS privacy permission is missing. Nothing in this package prompts for it: see `Permissions`.
    case permissionMissing(PermissionKind)
    case noFrontmostApplication
    case eventTapUnavailable
    case noDisplay
    case captureFailed(String)
    case audioUnavailable(String)

    public var errorDescription: String? {
        switch self {
        case .permissionMissing(.accessibility):
            return tr("Permesso Accessibilità mancante (Impostazioni di Sistema › Privacy e sicurezza › Accessibilità).",
                "Accessibility permission missing (System Settings › Privacy & Security › Accessibility).")
        case .permissionMissing(.screenRecording):
            return tr("Permesso Registrazione schermo mancante (Impostazioni di Sistema › Privacy e sicurezza › Registrazione schermo).",
                "Screen Recording permission missing (System Settings › Privacy & Security › Screen & System Audio Recording).")
        case .permissionMissing(.microphone):
            return tr("Permesso Microfono mancante (Impostazioni di Sistema › Privacy e sicurezza › Microfono).",
                "Microphone permission missing (System Settings › Privacy & Security › Microphone).")
        case .permissionMissing(.inputMonitoring):
            return tr("Permesso Monitoraggio input mancante (Impostazioni di Sistema › Privacy e sicurezza › Monitoraggio input).",
                "Input Monitoring permission missing (System Settings › Privacy & Security › Input Monitoring).")
        case .noFrontmostApplication:
            return tr("Nessuna app in primo piano.", "No app is in front.")
        case .eventTapUnavailable:
            return tr("Impossibile ascoltare tastiera e mouse: concedi Accessibilità (o Monitoraggio input) a OnlySky "
                    + "in Impostazioni di Sistema › Privacy e sicurezza, poi riavvia l'app.",
                "I can’t listen for the keyboard and mouse: allow Accessibility (or Input Monitoring) for OnlySky in System Settings › Privacy & "
                    + "Security, then restart the app.")
        case .noDisplay:
            return tr("Nessuno schermo disponibile per la cattura.", "No display to capture.")
        case .captureFailed(let detail):
            return tr("Cattura dello schermo non riuscita: \(detail)", "Couldn’t capture the screen: \(detail)")
        case .audioUnavailable(let detail):
            return tr("Microfono non disponibile: \(detail)", "Microphone unavailable: \(detail)")
        }
    }
}
