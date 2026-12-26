// OnlySkyApp — the ordinary windows, the one-time "agisci" explanation and the question before forgetting the voice.
import AppKit
import OnlySkyAppCore
import SwiftUI

/// A titled window hosting SwiftUI content; `onClose` runs when the user closes it.
@MainActor
final class HostedWindowController: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let title: () -> String
    var onClose: (() -> Void)?

    init<Content: View>(title: @autoclosure @escaping () -> String, language: LanguageModel, content: Content) {
        let host = NSHostingController(rootView: InCurrentLanguage(language, content: content))
        self.title = title
        window = NSWindow(contentViewController: host)
        window.title = title()
        window.styleMask = [.titled, .closable, .miniaturizable]
        // The title bar is of the same colour as the content under it.
        window.titlebarAppearsTransparent = true
        window.backgroundColor = SkyColor.windowNS
        if let painted = Content.self as? TitleBarColoring.Type {
            window.backgroundColor = painted.titleBarColor
            window.titleVisibility = .hidden
        }
        window.isReleasedWhenClosed = false
        super.init()
        window.delegate = self
        window.center()
    }

    var isVisible: Bool { window.isVisible }

    /// The content sees to itself (`InCurrentLanguage`).
    func languageChanged() {
        window.title = title()
    }

    /// Brings the window to the front (the app is an accessory: activate it so the window can take typing).
    func show() {
        if NSApp.isHidden { NSApp.unhide(nil) }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    func close() {
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }
}

enum ForgetVoiceQuestion {
    /// Asks once; «Annulla» is the default button. Returns whether the owner confirmed.
    @MainActor
    static func confirm() -> Bool {
        let alert = NSAlert()
        alert.messageText = OwnerVoiceTexts.forgetQuestion
        alert.informativeText = OwnerVoiceTexts.forgetExplanation
        alert.addButton(withTitle: OwnerVoiceTexts.cancel)
        alert.addButton(withTitle: OwnerVoiceTexts.forgetConfirm).hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn && UserInput.allows(.guarded, "forget voice")
    }
}

enum EraseLogQuestion {
    /// Asks once; «Annulla» is the default button. Returns whether the owner confirmed.
    @MainActor
    static func confirm() -> Bool {
        let alert = NSAlert()
        alert.messageText = SettingsTexts.logEraseQuestion
        alert.informativeText = SettingsTexts.logEraseExplanation
        alert.addButton(withTitle: OwnerVoiceTexts.cancel)
        alert.addButton(withTitle: SettingsTexts.logEraseConfirm).hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn && UserInput.allows(.guarded, "erase log")
    }

    @MainActor
    static func sayItFailed() {
        let alert = NSAlert()
        alert.messageText = SettingsTexts.logEraseFailed
        alert.informativeText = SettingsTexts.logEraseFailedExplanation
        alert.runModal()
    }
}

enum ActModeExplanation {
    /// The one-time explanation before the first switch to "agisci". Returns whether the user confirmed.
    @MainActor
    static func confirm() -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = ModeTexts.explanationTitle
        alert.informativeText = ModeTexts.explanationBody
        alert.addButton(withTitle: ModeTexts.stayButton)
        alert.addButton(withTitle: ModeTexts.activateButton)
        if NSApp.isHidden { NSApp.unhide(nil) }
        NSApp.activate()
        // The confirming click or key press must be genuine (never OnlySky's own synthetic input).
        return alert.runModal() == .alertSecondButtonReturn && UserInput.allows(.guarded, "agisci explanation")
    }
}
