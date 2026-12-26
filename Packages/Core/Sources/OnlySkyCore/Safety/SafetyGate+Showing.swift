// OnlySkyCore — the button that starts to show the screen to the others in a call. What is on it leaves the Mac at once, and nobody can take it
// back: the owner clicks, whoever asked and in every profile. To stop showing it never asks.
import OnlySkyContract

extension SafetyGate {
    /// Whole names only: "Share screen recordings with your team" is a line of a page. `container`: what is around a picture with no name.
    static func showsScreen(_ element: UIElement, container: String?, context: GateContext) -> Bool {
        // «Condividi schermo…» of the Finder shows another Mac's screen here.
        guard !SafetyLexicon.isTextInput(element), !SafetyPolicy.matches(context.bundleID, anyOf: ["com.apple.finder"]) else { return false }
        // «Condividi schermo (⇧⌘S)».
        var name = SafetyLexicon.matchForm(String(element.label.prefix { $0 != "(" && $0 != "," }))
        if name.isEmpty { name = container ?? "" }
        return screenButtons.contains(name) || (callButtons.contains(name) && isInCall(context))
    }

    private static func isInCall(_ context: GateContext) -> Bool {
        let host = context.pageHost?.lowercased() ?? ""
        return CallPhrases.hasCalls(bundleID: context.bundleID, host: host) || SafetyPolicy.matches(context.bundleID, anyOf: ["com.apple.FaceTime", "Cisco-Systems.Spark", "com.webex.meetingmanager"])
            || host == "webex.com" || host.hasSuffix(".webex.com")
    }

    private static let screenButtons = names([
        "Presenta ora", "Presenta adesso", "Condividi schermo", "Condividi lo schermo", "Condividi il mio schermo", "Condividi il tuo schermo", "Condividi schermo intero", "Condividi lo schermo intero",
        "Condividi tutto lo schermo", "Presenta schermo", "Presenta lo schermo", "Avvia condivisione schermo", "Avvia la condivisione dello schermo", "Inizia condivisione schermo", "Inizia a condividere lo schermo",
        "Invita a condividere il mio schermo", "Present now", "Present screen", "Present your screen", "Share screen", "Share the screen", "Share your screen", "Share my screen", "Share entire screen", "Share your entire screen",
        "Start screen share", "Start screen sharing", "Start sharing your screen", "Invite to share my screen",
        "Condividi questa finestra", "Condividi finestra", "Condividi questo schermo", "Share this window", "Share window", "Share this screen", "Start share",
    ])
    /// In a call they do the same, or confirm it; elsewhere they share a file, a link, a photo.
    private static let callButtons = names([
        "Condividi", "Presenta", "Share", "Present", "Condividi contenuto", "Condividi contenuti", "Share content", "Avvia condivisione", "Inizia a condividere", "Start sharing", "Inizia a presentare", "Start presenting",
        "Condividi questa scheda", "Condividi invece questa scheda", "Share this tab", "Share this tab instead", "Presenta qualcos'altro", "Present something else",
    ])
    private static func names(_ labels: [String]) -> Set<String> { Set(labels.map(SafetyLexicon.matchForm)) }
}
