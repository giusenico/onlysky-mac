// OnlySkyApp — the menu-bar app (LSUIElement: no Dock icon) that hosts a `Session`: status item, the bar,
// target ring, approval panel, settings and onboarding. The logic lives in OnlySkyAppCore (tested); this
// target is the AppKit/SwiftUI shell. See AppComposition for the launch path.
import AppKit
import OnlySkyAppCore

@main
enum OnlySkyAppMain {
    @MainActor
    static func main() {
        // First of all: every text read from here on is in the right language, and no setting is written before.
        let language = LanguageModel.atLaunch(in: AppPreferences.live())
        let app = NSApplication.shared
        let delegate = AppDelegate(language: language)
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        // NSApplication.delegate is weak: keep the delegate alive for the whole run loop.
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let language: LanguageModel
    private var composition: AppComposition?

    init(language: LanguageModel) {
        self.language = language
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.applicationIconImage = AppIcon.image()
        MainMenu.install()
        let composition = AppComposition(language: language)
        self.composition = composition
        composition.launch()
    }

    func applicationWillTerminate(_ notification: Notification) {
        composition?.shutdown()
    }

    /// Closing the settings or onboarding window must not quit a menu-bar app.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
