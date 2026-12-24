import ApplicationServices
import AVFoundation
import CoreGraphics
import Foundation

public enum PermissionKind: String, CaseIterable, Sendable {
    case accessibility, screenRecording, microphone, inputMonitoring

    /// The System Settings pane where the user grants it.
    public var settingsURL: URL {
        let anchor: String
        switch self {
        case .accessibility: anchor = "Privacy_Accessibility"
        case .screenRecording: anchor = "Privacy_ScreenCapture"
        case .microphone: anchor = "Privacy_Microphone"
        case .inputMonitoring: anchor = "Privacy_ListenEvent"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }
}

public enum PermissionState: String, CaseIterable, Sendable {
    case granted
    /// Not granted; the check-only API cannot tell "denied" from "never asked".
    case notGranted
    case notDetermined
    case denied
    case restricted

    public var isGranted: Bool { self == .granted }
}

public struct PermissionStatus: Equatable, Sendable {
    public let accessibility: PermissionState
    public let screenRecording: PermissionState
    public let microphone: PermissionState
    /// Needed by the global key monitor only if Accessibility does not already cover it.
    public let inputMonitoring: PermissionState

    public init(accessibility: PermissionState, screenRecording: PermissionState, microphone: PermissionState, inputMonitoring: PermissionState) {
        self.accessibility = accessibility
        self.screenRecording = screenRecording
        self.microphone = microphone
        self.inputMonitoring = inputMonitoring
    }

    /// The three permissions of the onboarding: Accessibility, Screen Recording, Microphone.
    public var allRequiredGranted: Bool {
        accessibility.isGranted && screenRecording.isGranted && microphone.isGranted
    }
}

/// Permission status and explicit requests. `status()` only uses check-only APIs and never prompts;
/// the `request…` functions are the only prompting calls in this package, for the app's onboarding.
public enum Permissions {
    public static func status() -> PermissionStatus {
        PermissionStatus(
            accessibility: state(trusted: AXIsProcessTrusted()),
            screenRecording: state(trusted: CGPreflightScreenCaptureAccess()),
            microphone: state(microphone: AVCaptureDevice.authorizationStatus(for: .audio)),
            inputMonitoring: state(trusted: CGPreflightListenEventAccess())
        )
    }

    /// Shows the system Accessibility prompt if the process is not trusted. Returns the current trust.
    @discardableResult
    public static func requestAccessibility() -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Shows the Screen Recording prompt (only the first time; afterwards System Settings is needed).
    @discardableResult
    public static func requestScreenRecording() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    /// Shows the Microphone prompt if never asked. Returns whether access is granted.
    public static func requestMicrophone() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    /// Shows the Input Monitoring prompt (only the first time).
    @discardableResult
    public static func requestInputMonitoring() -> Bool {
        CGRequestListenEventAccess()
    }

    static func state(trusted: Bool) -> PermissionState {
        trusted ? .granted : .notGranted
    }

    static func state(microphone: AVAuthorizationStatus) -> PermissionState {
        switch microphone {
        case .authorized: return .granted
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .notGranted
        }
    }
}
