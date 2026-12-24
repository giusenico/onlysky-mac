// OnlySkyPlatform — macOS adapters (Accessibility, input, capture, microphone, Keychain).
//
// Layout: every decision lives in a pure, internal type tested with fakes (element collection, stale
// target rule, key map, input interpretation, app name resolution, frame comparison, …). The public
// types are thin adapters that feed those pure types with real system data.
import Foundation
import OnlySkyContract

/// Errors thrown by the platform adapters. Messages are Italian and never contain secret values.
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
            return "Permesso Accessibilità mancante (Impostazioni di Sistema › Privacy e sicurezza › Accessibilità)."
        case .permissionMissing(.screenRecording):
            return "Permesso Registrazione schermo mancante (Impostazioni di Sistema › Privacy e sicurezza › Registrazione schermo)."
        case .permissionMissing(.microphone):
            return "Permesso Microfono mancante (Impostazioni di Sistema › Privacy e sicurezza › Microfono)."
        case .permissionMissing(.inputMonitoring):
            return "Permesso Monitoraggio input mancante (Impostazioni di Sistema › Privacy e sicurezza › Monitoraggio input)."
        case .noFrontmostApplication:
            return "Nessuna app in primo piano."
        case .eventTapUnavailable:
            return "Impossibile ascoltare tastiera e mouse: concedi Accessibilità (o Monitoraggio input) a OnlySky "
                + "in Impostazioni di Sistema › Privacy e sicurezza, poi riavvia l'app."
        case .noDisplay:
            return "Nessuno schermo disponibile per la cattura."
        case .captureFailed(let detail):
            return "Cattura dello schermo non riuscita: \(detail)"
        case .audioUnavailable(let detail):
            return "Microfono non disponibile: \(detail)"
        }
    }
}
