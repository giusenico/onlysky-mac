// The button that shows the screen to the others in a call: the owner clicks, whoever asked for it.
import CoreGraphics
import OnlySkyContract
import Testing
@testable import OnlySkyCore

@Suite("Safety — the screen shown to others")
struct SafetyScreenShownTests {
    private static let meet = (app: "Safari", id: "com.apple.Safari", host: "meet.google.com" as String?), zoom = (app: "zoom.us", id: "us.zoom.xos", host: nil as String?)
    private static let teams = (app: "Microsoft Teams", id: "com.microsoft.teams2", host: nil as String?), page = (app: "Safari", id: "com.apple.Safari", host: "example.com" as String?)

    private func judged(_ label: String, in place: (app: String, id: String, host: String?), _ profile: SafetyProfile = .relaxed, by action: Action = .press(1), said: String = "Condividi lo schermo", around: [String] = []) async -> GateDecision {
        let button = UIElement(id: 1, role: "AXButton", label: label, value: nil, frame: CGRect(x: 0, y: 0, width: 40, height: 40), enabled: true, focused: true, secure: false)
        let context = GateContext(utterance: said, appName: place.app, bundleID: place.id, containerLabels: around, pageHost: place.host)
        return await SafetyGate(policy: SafetyPolicy(profile: profile)).decide(action, target: button, context: context)
    }

    @Test("Asks wherever it is, in both profiles, with a click, a point or a key", arguments: [
        "Presenta ora", "Condividi schermo", "Condividi lo schermo", "Condividi il tuo schermo", "Present now", "Share screen", "Share Screen (⇧⌘S)", "Share your screen", "Share my screen",
        "Share This Window", "Share this screen", "Condividi questa finestra", "Start share",
    ])
    func asks(_ label: String) async {
        for place in [Self.meet, Self.zoom, Self.teams, Self.page, (app: "FaceTime", id: "com.apple.FaceTime", host: nil)] {
            for profile in [SafetyProfile.relaxed, .strict] {
                for action in [Action.press(1), .clickPoint(x: 20, y: 20), .key(KeyChord(modifiers: [], key: "return"))] {
                    let decision = await judged(label, in: place, profile, by: action)
                    #expect(decision == .confirm(.screenShown, "può mostrare il tuo schermo agli altri"), "\(place.app) \(action)")
                }
            }
        }
    }

    @Test("A bare «Condividi» only in a call's app or page", arguments: ["Condividi", "Share", "Presenta", "Present"])
    func bare(_ label: String) async {
        let webex = (app: "Safari", id: "com.apple.Safari", host: "acme.webex.com" as String?), faceTime = (app: "FaceTime", id: "com.apple.FaceTime", host: nil as String?)
        for place in [Self.meet, Self.zoom, Self.teams, webex, faceTime] { #expect(await judged(label, in: place).code == .screenShown, "\(place.app)") }
        for place in [Self.page, (app: "Finder", id: "com.apple.finder", host: nil), (app: "Foto", id: "com.apple.Photos", host: nil)] { #expect(await judged(label, in: place).code != .screenShown, "\(place.app)") }
    }

    @Test("To stop it never asks; what only looks like it is judged as before", arguments: [
        "Interrompi condivisione", "Interrompi presentazione", "Stop sharing", "Stop presenting", "Condividi link", "Share screen recordings with your team", "Condivisione schermo", "Presentazioni", "Presenter view",
    ])
    func others(_ label: String) async {
        for place in [Self.meet, Self.page] { #expect(await judged(label, in: place) == .allow, "\(place.host ?? "")") }
    }

    /// «Condividi schermo…» of a Mac on the network shows that Mac's screen here.
    @Test("Not the Finder's own")
    func finder() async { #expect(await judged("Condividi schermo…", in: (app: "Finder", id: "com.apple.finder", host: nil)).code != .screenShown) }

    @Test("A picture inside the button is the button; a right click only opens a menu")
    func around() async {
        #expect(await judged("", in: Self.meet, by: .clickPoint(x: 20, y: 20), around: ["Presenta ora"]).code == .screenShown)
        #expect(await judged("Presenta ora", in: Self.meet, by: .pointerClick(x: 20, y: 20, button: .right, count: 1, modifiers: [])).code != .screenShown)
    }
}
