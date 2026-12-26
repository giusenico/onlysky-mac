// OnlySkyAppCore — where the app's preferences live: `UserDefaults` of the app (never the API key).
// The keys `onlysky run` also reads (limits, monthly cap, excluded and sensitive additions) and the domain
// come from Kit's `SharedSettings`, so the app and the CLI cannot drift apart.
import Foundation
import OnlySkyKit

/// The subset of `UserDefaults` the app uses; tests pass `InMemoryPreferences`.
public protocol PreferenceStoring: AnyObject {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
    func removeObject(forKey key: String)
}

extension UserDefaults: PreferenceStoring {}

/// In-memory preferences (tests, previews).
public final class InMemoryPreferences: PreferenceStoring {
    private var values: [String: Any] = [:]

    public init() {}

    public func object(forKey key: String) -> Any? { values[key] }

    public func set(_ value: Any?, forKey key: String) {
        values[key] = value
    }

    public func removeObject(forKey key: String) {
        values[key] = nil
    }
}

/// Every preference key. The API key is never among them: it lives in the Keychain only.
public enum PreferenceKey {
    public static let mode = "mode"
    public static let rememberAct = "rememberAct"
    public static let actExplained = "actExplanationShown"
    public static let maxSeconds = SharedSettings.Key.maxSeconds
    /// The monthly API spend cap in dollars, passed to the session as `monthlyCapUSD`.
    public static let monthlyCapUSD = SharedSettings.Key.monthlyCapUSD
    /// Only the user's additions: the defaults are always added back when loading.
    public static let excludedAdditions = SharedSettings.Key.excludedAdditions
    public static let sensitiveAdditions = SharedSettings.Key.sensitiveAdditions
    /// «Leggi le risposte ad alta voce» (default off: replies are written on screen). A new key: the old
    /// `voiceReplies` (default on) is no longer read, so existing installs start written too.
    public static let spokenReplies = SharedSettings.Key.spokenReplies
    /// Bool: Kit reacts as soon as a sentence ends (default on).
    public static let quickReaction = SharedSettings.Key.quickReaction
    /// «Conferme»: Core's `SafetyProfile` raw value (default `relaxed`).
    public static let safetyProfile = SharedSettings.Key.safetyProfile
    /// Bool: a soft sound when the approval panel appears (default on).
    public static let approvalSound = "approval.sound"
    /// Bool: the alerts are spoken too (default on).
    public static let alertVoice = "alert.voice"
    public static let talkKeyCode = "talkKeyCode"
    public static let typeShortcut = "typeShortcut"
    /// Where the owner wants the bar (`BarSlot`; absent: by itself) and how big its text (`BarTextSize`).
    public static let barPlace = "bar.place"
    public static let barTextSize = "bar.textSize"
    /// [String]: what the owner wants remembered for good (Kit's `OwnerPreferences`), as they said or wrote it.
    public static let ownerPreferences = "owner.preferences"
    public static let pace = "acting.pace"
    /// Set after the first successful `prepare()` of the speech model (~480 MB download).
    public static let voicePrepared = "voiceModelPrepared"
    public static let onboardingShown = "onboardingShown"
    /// The first continuous-listening explanation was accepted (an earlier version: every sentence a command). Only
    /// read now: listening still resumes at launch, and the current explanation is shown once.
    public static let continuousListeningExplained = "continuousListeningExplained"
    /// The current explanation was accepted once (it is shown again only when the model is missing). A new key each
    /// time the text changes on what leaves the Mac.
    public static let continuousListeningExplainedNow = "continuousListeningExplained.v2"
    /// «Ascolta solo me» (default off): given back to every session. The voice itself is never a preference (Kit's file).
    public static let onlyOwner = "voice.onlyOwner"
    /// «Riattiva l'ascolto continuo all'avvio» (default off).
    public static let continuousListeningRelaunch = "continuousListening.relaunch"
}

public enum AppPreferences {
    public static let bundleIdentifier = SharedSettings.domain

    /// The app's own defaults: `.standard` inside OnlySky.app (its domain is the bundle id); a suite with
    /// the same name when run outside the bundle (`swift run`), so both read the same domain.
    public static func live() -> UserDefaults {
        if Bundle.main.bundleIdentifier == bundleIdentifier { return .standard }
        return UserDefaults(suiteName: bundleIdentifier) ?? .standard
    }
}
