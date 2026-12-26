// OnlySkyCore — «disattiva il microfono», «spegni la videocamera» during a call: those of the call, with Zoom, Meet or Teams in front.
//
// The call's own button is pressed, when the screen shows it: its name says which way it goes, and one that is already as asked is left alone.
// Never the app's key, which changes it whatever it is: with the camera off already, «spegni la videocamera» would open it in front of
// everybody. With no button in sight (Zoom hides its own) the planner looks. OnlySky's own microphone is another matter («smetti di ascoltare»).
import OnlySkyContract

public enum CallPhrases {
    enum Device { case microphone, camera }
    struct Order: Equatable {
        let device: Device
        let isOn: Bool
    }

    /// What `utterance` would be in a call.
    static func order(_ utterance: String) -> Order? {
        let words = TextNormalizer.words(utterance)
        guard !words.isEmpty, words.count <= 12 else { return nil }
        return orders[words.joined(separator: " ")] ?? orders[BoardPhrases.withoutCourtesy(words).joined(separator: " ")]
    }

    public static func isOrder(_ utterance: String) -> Bool { order(utterance) != nil }

    /// `utterance` is about the call, with the app of one in front, and not about OnlySky's own microphone.
    public static func isForCall(_ utterance: String, on snapshot: UISnapshot) -> Bool { isOrder(utterance) && hasCalls(snapshot) }

    /// Where «spegni il microfono» goes while a call goes on, when it is of none of the apps above. `line`: nothing was turned off, and how to
    /// say which. In an app that has calls too it may be the one in front: the planner looks.
    public static func routeBehind(_ utterance: String, front snapshot: UISnapshot, saying line: String) -> Route? {
        guard order(utterance) == Order(device: .microphone, isOn: false), !hasCalls(snapshot) else { return nil }
        return SafetyPolicy.matches(snapshot.bundleID, anyOf: otherApps) ? .planner : .instant([.say(line)])
    }

    static func route(_ utterance: String, in snapshot: UISnapshot) -> Route? {
        guard let order = order(utterance), hasCalls(snapshot) else { return nil }
        // Not the executor either, which would not see how it is.
        guard let button = button(for: order.device, in: snapshot) else { return .planner }
        guard button.isOn != order.isOn else { return .instant([.say(already(order))]) }
        return .element(ElementMatch(element: button.element, score: 1, action: .press(button.element.id)))
    }

    // MARK: - The call

    private static let bundleIDs: Set<String> = ["us.zoom.xos", "com.microsoft.teams", "com.microsoft.teams2"]
    private static let otherApps: Set<String> = [
        "com.apple.FaceTime", "net.whatsapp.WhatsApp", "ru.keepcoder.Telegram", "org.whispersystems.signal-desktop", "com.tinyspeck.slackmacgap", "com.hnc.Discord", "Cisco-Systems.Spark", "com.skype.skype",
    ]
    private static let hosts: Set<String> = ["meet.google.com", "teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft", "app.zoom.us"]

    private static func hasCalls(_ snapshot: UISnapshot) -> Bool { hasCalls(bundleID: snapshot.bundleID, host: snapshot.pageHost) }

    static func hasCalls(bundleID: String, host: String?) -> Bool {
        SafetyPolicy.matches(bundleID, anyOf: bundleIDs) || host.map { hosts.contains($0.lowercased()) } == true
    }

    /// The call's own button, which is named after what it would do. Nil when there is none, or more than one.
    private static func button(for device: Device, in snapshot: UISnapshot) -> (element: UIElement, isOn: Bool)? {
        let found = snapshot.elements.compactMap { element -> (element: UIElement, isOn: Bool)? in
            guard element.enabled, ElementRoles.isActionable(element) else { return nil }
            // «Disattiva microfono (⌘ + D)».
            let name = TextNormalizer.normalize(String(element.label.prefix { $0 != "(" && $0 != "," }))
            guard let label = labels[name], label.device == device else { return nil }
            return (element, label.isOn)
        }
        return found.count == 1 ? found[0] : nil
    }

    private static func table(_ entries: [(Device, Bool, [String])]) -> [String: Order] {
        var table: [String: Order] = [:]
        for (device, isOn, phrases) in entries {
            for phrase in phrases { table[TextNormalizer.words(phrase).joined(separator: " ")] = Order(device: device, isOn: isOn) }
        }
        return table
    }

    /// `isOn`: how it is while the button has that name.
    private static let labels = table([
        (.microphone, true, [
            "Turn off microphone", "Turn off mic", "Mute", "Mute mic", "Mute microphone", "Mute my audio", "Mute audio", "Disattiva microfono", "Disattiva il microfono", "Disattiva audio", "Disattiva l'audio",
            "Disattiva il mio audio",
        ]),
        (.microphone, false, [
            "Turn on microphone", "Turn on mic", "Unmute", "Unmute mic", "Unmute microphone", "Unmute my audio", "Unmute audio", "Attiva microfono", "Attiva il microfono", "Riattiva microfono", "Riattiva il microfono",
            "Attiva audio", "Riattiva audio", "Riattiva l'audio", "Riattiva il mio audio",
        ]),
        (.camera, true, [
            "Turn off camera", "Turn camera off", "Stop video", "Stop my video", "Turn off video", "Disattiva videocamera", "Disattiva la videocamera", "Disattiva fotocamera", "Disattiva la fotocamera", "Interrompi video",
            "Interrompi il video", "Spegni videocamera", "Spegni fotocamera",
        ]),
        (.camera, false, [
            "Turn on camera", "Turn camera on", "Start video", "Start my video", "Turn on video", "Attiva videocamera", "Attiva la videocamera", "Attiva fotocamera", "Attiva la fotocamera", "Avvia video", "Avvia il video",
            "Accendi videocamera", "Accendi fotocamera",
        ]),
    ])

    // MARK: - What is said

    private static let orders: [String: Order] = {
        let microphone = ["microfono", "il microfono", "il mio microfono", "il microfono della chiamata"]
        let camera = EnglishSpeech.each(["", "la", "la mia"], ["videocamera", "telecamera", "fotocamera", "webcam", "camera"])
        let (off, on) = (["disattiva", "disattivami", "spegni", "spegnimi", "chiudi", "disattivare", "spegnere"], ["attiva", "riattiva", "attivami", "riattivami", "accendi", "riaccendi", "accendimi", "apri", "riapri", "attivare", "riattivare", "accendere"])
        let (mic, cam) = (["mic", "microphone"], ["camera", "video", "webcam"])
        // «Turn off your mic» is OnlySky's own.
        let mine = ["the", "my"]
        return table([
            (.microphone, false, EnglishSpeech.each(off + ["silenzia", "metti in muto", "muta"], microphone) + ["mettimi in muto", "mettermi in muto", "silenziami"]
                + EnglishSpeech.each(["turn off", "switch off", "disable", "mute"], mine, mic) + EnglishSpeech.each(["turn", "switch"], mine, mic, ["off"]) + ["mute me", "mute myself", "put me on mute"]),
            (.microphone, true, EnglishSpeech.each(on, microphone) + ["toglimi il muto", "toglimi dal muto", "togliermi il muto"]
                + EnglishSpeech.each(["turn on", "turn back on", "switch on", "enable", "unmute"], mine, mic) + EnglishSpeech.each(["turn", "switch"], mine, mic, ["on", "back on"]) + ["unmute me", "unmute myself", "take me off mute"]),
            (.camera, false, EnglishSpeech.each(off, camera) + EnglishSpeech.each(["turn off", "switch off", "disable", "stop"], mine, cam) + EnglishSpeech.each(["turn", "switch"], mine, cam, ["off"])),
            (.camera, true, EnglishSpeech.each(on, camera) + EnglishSpeech.each(["turn on", "turn back on", "switch on", "enable", "start"], mine, cam) + EnglishSpeech.each(["turn", "switch"], mine, cam, ["on", "back on"])),
        ])
    }()

    private static func already(_ order: Order) -> String {
        switch (order.device, order.isOn) {
        case (.microphone, false): tr("Il microfono della chiamata è già spento.", "The call’s microphone is already off.")
        case (.microphone, true): tr("Il microfono della chiamata è già acceso.", "The call’s microphone is already on.")
        case (.camera, false): tr("La videocamera della chiamata è già spenta.", "The call’s camera is already off.")
        case (.camera, true): tr("La videocamera della chiamata è già accesa.", "The call’s camera is already on.")
        }
    }
}
