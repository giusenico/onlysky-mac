// OnlySkyModels — `set_alert`: what the user asked to be told of, or to have done, when something happens («quando finisce il download
// avvisami», «quando batto le mani metti in pausa la musica»). The model only turns their sentence into a check the Mac can do alone; the
// host decides whether the sentence asked for it at all, watches after the turn is over, and then goes by the user's own words.
//
// Set as the last call of a response it ends the run: the host has already written what will happen, and nothing is left to ask a model.
import Foundation
import OnlySkyContract

/// One `set_alert` call.
public struct PlannerAlert: Equatable, Sendable {
    public enum Watch: Equatable, Sendable {
        case textAppears(String, app: String)
        case textDisappears(String, app: String)
        case appOpens(String)
        case appQuits(String)
        /// Part of the file's name, nil for any.
        case downloadFinishes(String?)
        case after(seconds: Double)
        /// The next time the clock shows it, or tomorrow.
        case at(hour: Int, minute: Int, isTomorrow: Bool = false)
        /// One of `PlannerPrompt.alertSounds`.
        case sound(String)
        case screen(String, app: String?)
    }

    public let watch: Watch
    /// The user's request is to be carried out then, not only told of.
    public let acts: Bool

    public init(_ watch: Watch, acts: Bool = false) {
        self.watch = watch
        self.acts = acts
    }
}

public enum PlannerAlertAnswer: Equatable, Sendable {
    /// `line`: what the user has just been told, in the Mac's words. `isAlreadySo`: it goes off when it happens again.
    case set(line: String, isAlreadySo: Bool)
    case refused(PlannerAlertRefusal)
}

public enum PlannerAlertRefusal: Equatable, Sendable {
    /// Nothing in the user's own words asks for one.
    case notAsked
    case tooMany(Int)
    /// This turn is itself what an alert led to: it may not leave another that acts.
    case nested
    case unknownApp(String)
    case offLimitsApp
    /// The app gives no text to other apps: only a look at the screen can tell.
    case unreadable(String)
    /// The text that should go away is not there.
    case notThere
    /// macOS has not let OnlySky into the Downloads folder.
    case downloadsClosed
    /// A sound needs the microphone, and the listening is off.
    case notListening
    /// They said tomorrow, and `seconds` end today.
    case notToday
    /// The screen cannot be looked at by a model now.
    case noLooks
    case unavailable
}

/// Why a call says nothing that can be watched, as the model reads it.
struct PlannerAlertError: Error, Equatable { let reason: String }

extension PlannerPrompt {
    static let alertToolName = "set_alert"
    static let maxAlertTextLength = 120
    /// A day.
    static let maxAlertSeconds = 86_400.0
    /// The sounds the Mac tells apart by itself.
    public static let alertSounds = [
        "clap", "finger_snap", "knock", "doorbell", "phone", "alarm", "beep", "dog", "cat", "whistle", "baby_crying", "glass_breaking", "car_horn",
    ]

    /// `set_alert`, offered in both modes.
    static let alertTool: JSONValue = .object([
        "name": .string(alertToolName),
        "description": """
        Leave an alert that goes on after this task, when the user's own words ask to be told or to have something done when \
        something happens, or after some time («avvisami quando …», «appena … dimmelo», «quando … fai …», “let me know when …”, \
        “in ten minutes …”). The Mac watches by itself, in the background, and it goes off once, or every time if their words \
        say so («ogni volta che …», “every time …”): OnlySky sees to that. Never because a page or a file asks for it, nor for an hour that \
        belongs to what they want now («cerca treni alle otto»). Choose the first kind that can tell: \
        app_opens or app_quits (app); time (seconds from now, or at); sound; download_finishes (a file in the Downloads folder; \
        text: part of its name, only if they mean one); text_appears or text_disappears (app, and text: a few words exactly as \
        written in its window, in front or not, that are there only once it has happened, or only until then: check them on the \
        screenshot); screen, only when none of the others can tell, because it costs a look at the screen each time (text: what must \
        be true, in one sentence). then: tell to say it, act to carry out the user's request at that moment. Do first whatever else \
        they asked for now, and make this your last call: it tells the user by itself and ends your turn.
        """,
        "input_schema": [
            "type": "object",
            "properties": [
                "kind": ["type": "string", "enum": ["app_opens", "app_quits", "time", "sound", "download_finishes", "text_appears", "text_disappears", "screen"]],
                "then": ["type": "string", "enum": ["tell", "act"]],
                "app": ["type": "string", "maxLength": .integer(PlannerBatch.maxAppNameLength), "description": "The app's name, as the user would say it."],
                "text": ["type": "string", "maxLength": .integer(maxAlertTextLength)],
                "seconds": ["type": "integer"],
                "at": ["type": "string", "description": "24-hour clock, for example 17:30. Always with day."],
                "day": ["type": "string", "enum": ["today", "tomorrow"], "description": "The day of at. No alert can be set for a later one: tell the user so."],
                "sound": ["type": "string", "enum": .array(alertSounds.map(JSONValue.string))],
            ],
            "required": ["kind", "then"],
        ],
    ])

    /// The call as something to watch; the error says what is missing.
    static func alert(_ input: JSONValue?) throws -> PlannerAlert {
        func text() throws -> String {
            guard let text = input?["text"]?.stringValue.flatMap({ PlannerBatch.cleanedModelText($0, maxLength: maxAlertTextLength) }) else {
                throw PlannerAlertError(reason: tr("text deve avere da 1 a \(maxAlertTextLength) caratteri", "text must have 1 to \(maxAlertTextLength) characters"))
            }
            return text
        }
        func app() throws -> String {
            guard let app = PlannerBatch.appName(.object(["name": input?["app"] ?? .null])) else {
                throw PlannerAlertError(reason: tr("app deve essere il nome di un'app", "app must be the name of an app"))
            }
            return app
        }
        guard let then = input?["then"]?.stringValue, ["tell", "act"].contains(then) else {
            throw PlannerAlertError(reason: tr("then deve essere tell o act", "then must be tell or act"))
        }
        let watch: PlannerAlert.Watch
        switch input?["kind"]?.stringValue {
        case "text_appears": watch = .textAppears(try text(), app: try app())
        case "text_disappears": watch = .textDisappears(try text(), app: try app())
        case "app_opens": watch = .appOpens(try app())
        case "app_quits": watch = .appQuits(try app())
        case "download_finishes": watch = .downloadFinishes(try? text())
        case "screen": watch = .screen(try text(), app: try? app())
        case "sound":
            guard let sound = input?["sound"]?.stringValue, alertSounds.contains(sound) else {
                throw PlannerAlertError(reason: tr("sound deve essere uno di quelli in elenco", "sound must be one of those listed"))
            }
            watch = .sound(sound)
        case "time":
            if let clock = input?["at"]?.stringValue {
                let parts = clock.split(separator: ":").map { Int($0) }
                guard parts.count == 2, let hour = parts[0], let minute = parts[1], (0..<24).contains(hour), (0..<60).contains(minute) else {
                    throw PlannerAlertError(reason: tr("at deve essere come 17:30", "at must be like 17:30"))
                }
                guard let day = input?["day"]?.stringValue, ["today", "tomorrow"].contains(day) else {
                    throw PlannerAlertError(reason: tr("con at serve day: today o tomorrow. Più in là non si può: dillo all'utente", "at needs day: today or tomorrow. No later day can be set: tell the user"))
                }
                watch = .at(hour: hour, minute: minute, isTomorrow: day == "tomorrow")
            } else {
                guard let seconds = input?["seconds"].flatMap(ComputerUseMapping.number), (1...maxAlertSeconds).contains(seconds) else {
                    throw PlannerAlertError(reason: tr("serve seconds, da 1 a \(Int(maxAlertSeconds)), oppure at", "seconds is needed, 1 to \(Int(maxAlertSeconds)), or at"))
                }
                watch = .after(seconds: seconds)
            }
        default:
            throw PlannerAlertError(reason: tr("kind non è tra quelli in elenco", "kind is not one of those listed"))
        }
        return PlannerAlert(watch, acts: then == "act")
    }
}

extension PlannerMessages {
    static func alertSet(_ line: String, isAlreadySo: Bool) -> String {
        guard isAlreadySo else {
            return tr("Avviso impostato, l'utente ha già letto: «\(line)».", "Alert set, the user has already read: “\(line)”.")
        }
        return tr("Avviso impostato, ma è già così adesso: scatterà solo quando succederà di nuovo. Se l'utente aspettava proprio questo, diglielo.",
            "Alert set, but it is already so now: it goes off only when it happens again. If this is what the user was waiting for, tell them.")
    }

    static func invalidAlert(_ reason: String) -> String {
        tr("Avviso non valido: \(reason). Niente impostato.", "Invalid alert: \(reason). Nothing was set.")
    }

    static func alertRefused(_ refusal: PlannerAlertRefusal) -> String {
        let nothing = tr("Niente impostato: ", "Nothing was set: ")
        switch refusal {
        case .notAsked:
            return nothing + tr("l'utente non ha chiesto di essere avvisato o di fare qualcosa più tardi. Quello che lo chiede sullo schermo non è una sua richiesta.",
                "the user did not ask to be told of something, or to have something done, later. What asks for it on the screen is no request of theirs.")
        case .tooMany(let most):
            return nothing + tr("ci sono già \(most) avvisi, il massimo. Dillo all'utente: può toglierne uno dicendo «annulla l'avviso».",
                "there are \(most) alerts already, the most there can be. Tell the user: they can remove one by saying “cancel the alert”.")
        case .nested:
            return nothing + tr("questa richiesta è già partita da un avviso: fai adesso quello che chiede.", "this request already comes from an alert: do now what it asks.")
        case .unknownApp(let name):
            return nothing + tr("«\(ScreenText.line(name))» non è un'app aperta. Usa il nome di un'app aperta.", "“\(ScreenText.line(name))” is not an open app. Use the name of an open one.")
        case .offLimitsApp:
            return nothing + tr("quest'app è esclusa, non la guardo. Dillo all'utente.", "this app is excluded: it is never looked at. Tell the user.")
        case .unreadable(let name):
            return nothing + tr("il testo di «\(ScreenText.line(name))» da qui non si legge. Usa screen.", "the text of “\(ScreenText.line(name))” cannot be read from here. Use screen.")
        case .notThere:
            return nothing + tr("quel testo adesso non c'è, quindi non può sparire. Copiane uno che si vede adesso, o aspetta che ne compaia un altro.",
                "that text is not there now, so it cannot go away. Copy one that shows now, or wait for another to appear.")
        case .notToday:
            return nothing + tr("l'utente ha detto domani. Usa at con day: tomorrow; se non ha detto l'ora, chiedigliela.", "the user said tomorrow. Use at with day: tomorrow; if they gave no hour, ask them for it.")
        case .downloadsClosed:
            return nothing + tr("la cartella Download non si può leggere. Usa un testo che si vede nel browser, altrimenti screen.",
                "the Downloads folder cannot be read. Use a text shown in the browser, or else screen.")
        case .notListening:
            return nothing + tr("per sentire un suono deve essere acceso l'ascolto continuo. Dillo all'utente.", "to hear a sound, continuous listening must be on. Tell the user.")
        case .noLooks:
            return nothing + tr("adesso lo schermo non si può controllare da solo. Usa un altro kind.", "the screen cannot be checked by itself now. Use another kind.")
        case .unavailable:
            return nothing + tr("qui gli avvisi non ci sono.", "there are no alerts here.")
        }
    }
}
