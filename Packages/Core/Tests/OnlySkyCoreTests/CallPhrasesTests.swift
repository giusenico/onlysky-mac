import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let (notes, safari) = ("com.apple.Notes", "com.apple.Safari")

@Suite("The microphone and the camera of a call")
struct CallPhrasesTests {
    private let zoom = "us.zoom.xos"
    private func pressed(_ said: String, _ screen: UISnapshot) -> Action? {
        if case .element(let match) = Router().route(said, snapshot: screen) { match.action } else { nil }
    }

    @Test("The button that the call shows is pressed, whatever language each is in", arguments: [
        ("Disattiva il microfono", "Turn off microphone (⌘ + d)"), ("spegni il microfono", "Disattiva microfono (⌘ + D)"), ("Mute my microphone", "Mute mic"), ("mettimi in muto", "Mute my audio"),
        ("Riattiva il microfono", "Turn on microphone"), ("unmute me", "Unmute"), ("Spegni la videocamera", "Turn off camera (⌘ + e)"), ("Turn off my camera", "Disattiva videocamera"), ("accendi la videocamera", "Start video"),
    ])
    func button(_ said: String, _ label: String) {
        for screen in [
            appInFront(safari, host: "meet.google.com", ["Chat", label]), appInFront("com.microsoft.teams2", ["Chat", label]), appInFront(zoom, title: "Zoom Meeting", ["Chat", label]),
        ] {
            #expect(pressed(said, screen) == .press(2))
            #expect(CallPhrases.isForCall(said, on: screen))
        }
        // No call: nobody's microphone is known.
        #expect(pressed(said, appInFront(safari, host: "example.com", ["Chat", label])) == nil && pressed(said, appInFront(notes, ["Chat", label])) == nil)
    }

    @Test("One that is already as asked is left alone")
    func already() {
        let muted = appInFront(safari, host: "meet.google.com", ["Turn on microphone", "Turn off camera"])
        #expect(Router().route("Disattiva il microfono", snapshot: muted) == .instant([.say(tr("Il microfono della chiamata è già spento.", "The call’s microphone is already off."))]))
        #expect(Router().route("Turn on my camera", snapshot: muted) == .instant([.say(tr("La videocamera della chiamata è già accesa.", "The call’s camera is already on."))]))
        #expect(pressed("Riattiva il microfono", muted) == .press(1) && pressed("Spegni la videocamera", muted) == .press(2))
    }

    @Test("With its button out of sight nobody knows how it is: no key and no click, the planner looks", arguments: [
        "Disattiva il microfono", "Spegni la videocamera", "Riattiva il microfono", "Accendi la videocamera", "Mute my microphone", "Turn off my camera", "unmute me", "Turn on my camera",
    ])
    func hidden(_ said: String) {
        for screen in [
            appInFront(zoom, title: "Zoom Meeting"), appInFront(zoom, title: "Riunione Zoom", ["Chat", "Partecipanti", "Reazioni", "Condividi", "Altro", "Esci"]), appInFront(zoom, title: "Zoom Workplace"), appInFront("com.microsoft.teams2"),
            appInFront(safari, host: "meet.google.com"), appInFront(safari, host: "meet.google.com", ["Mute", "Mute", "Stop video", "Stop video", "Unmute", "Unmute", "Start video", "Start video"]),
        ] {
            #expect(Router().route(said, snapshot: screen) == .planner, "\(screen.windowTitle ?? screen.bundleID)")
            // Still about the call, not about OnlySky's own microphone.
            #expect(CallPhrases.isForCall(said, on: screen))
        }
        #expect(!CallPhrases.isForCall(said, on: appInFront(notes)))
    }

    @Test("OnlySky's own microphone, and the end of the call, are other things", arguments: ["Smetti di ascoltare", "Turn off your microphone", "Riaggancia", "Metti in muto Marco", "Mute everyone", "Muto"])
    func others(_ said: String) { #expect(!CallPhrases.isOrder(said)) }
}
