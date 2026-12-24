// OnlySkyKit — the owner's settings as the app stores them (defaults domain `local.onlysky.app`), read-only,
// so `onlysky run` applies the same excluded and sensitive apps, run limits, monthly cap, safety profile and
// reply mode (written only, or also spoken) as the app.
//
// The keys and value formats are the app's (`SettingsModel`, `PreferenceKey`): the app should use these
// constants. The mode is never read: the CLI stays in dry-run unless `--act`. Excluded and sensitive
// additions are added to the defaults and never remove one; a limit or cap outside the app's valid range,
// or of the wrong type, is ignored (the default stays). A missing or unreadable domain gives the defaults.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform

public struct SharedSettings: Equatable, Sendable {
    /// The app's defaults domain (its bundle identifier).
    public static let domain = "local.onlysky.app"

    /// Defaults keys, as the app writes them.
    public enum Key {
        public static let maxSeconds = "limits.maxSeconds"
        public static let monthlyCapUSD = "limits.monthlyCapUSD"
        /// Only the owner's additions ([String] of bundle IDs): the defaults are always added back.
        public static let excludedAdditions = "excludedBundleIDs.additions"
        public static let sensitiveAdditions = "sensitiveBundleIDs.additions"
        /// Bool: replies are also spoken aloud (default false: written on screen only).
        public static let spokenReplies = "replies.spoken"
        /// String: a `SafetyProfile` raw value, "relaxed" (the default) or "strict" (the app's «Conferme»).
        public static let safetyProfile = "confirmations.profile"
        /// Bool: continuous listening reacts while the owner is still speaking (live partial transcripts: a stop
        /// word acts at once, a complete command closes its sentence early). Default true.
        public static let quickReaction = "listening.quickReaction"
    }

    /// Replies are written on screen only unless the owner turns speech on.
    public static let defaultSpokenReplies = false
    /// Continuous listening reacts while the owner speaks unless the owner turns it off.
    public static let defaultQuickReaction = true
    /// The gate confirms only consequential actions unless the owner picks `.strict`.
    public static let defaultSafetyProfile = SafetyProfile.relaxed

    /// The app's valid ranges; a stored value outside them is ignored.
    public static let secondsRange: ClosedRange<Double> = 10...600
    public static let monthlyCapRange: ClosedRange<Double> = 1...1000

    /// Password managers missing from Core's list, always excluded (the app's own fixed additions).
    public static let extraExcludedBundleIDs: Set<String> = [
        "com.agilebits.onepassword-osx", "com.agilebits.onepassword4", "com.dashlane.Dashlane",
        "com.hicknhacksoftware.MacPass", "com.markmcguill.strongbox.mac", "in.sinew.Enpass-Desktop",
        "me.proton.pass.electron", "com.keepersecurity.passwordmanager", "com.nordsec.nordpass",
    ]

    public var limits: RunLimits
    public var monthlyCapUSD: Double
    /// The owner's additions (normalised), on top of the defaults.
    public var excludedAdditions: Set<String>
    public var sensitiveAdditions: Set<String>
    /// The keys whose stored value was taken, for `onlysky doctor`.
    public var pickedUp: [String]
    /// Replies (answers, questions, explanations) are also spoken. False: written on screen only, with no
    /// speech wait, no microphone mute and no self-echo window (`SessionDependencies.spokenReplies`).
    public var spokenReplies: Bool
    /// How readily the gate asks for confirmation; `policy` carries it (and so its risk threshold).
    public var safetyProfile: SafetyProfile
    /// Continuous listening reacts while the owner is still speaking (`SessionDependencies.quickReaction`).
    public var quickReaction: Bool

    public init(
        limits: RunLimits = RunLimits(), monthlyCapUSD: Double = MonthlySpend.defaultCapUSD,
        excludedAdditions: Set<String> = [], sensitiveAdditions: Set<String> = [], pickedUp: [String] = [],
        spokenReplies: Bool = SharedSettings.defaultSpokenReplies,
        safetyProfile: SafetyProfile = SharedSettings.defaultSafetyProfile,
        quickReaction: Bool = SharedSettings.defaultQuickReaction
    ) {
        self.limits = limits
        self.monthlyCapUSD = monthlyCapUSD
        self.excludedAdditions = excludedAdditions
        self.sensitiveAdditions = sensitiveAdditions
        self.pickedUp = pickedUp
        self.spokenReplies = spokenReplies
        self.safetyProfile = safetyProfile
        self.quickReaction = quickReaction
    }

    /// The defaults' safety policy plus the owner's additions, OnlySky itself and the extra password
    /// managers (never fewer apps than `SafetyPolicy.default`), with the owner's profile and no explicit
    /// risk threshold, so the profile's applies (`SafetyProfile.riskThreshold`: 0.85 relaxed, 0.6 strict).
    public var policy: SafetyPolicy {
        var policy = SafetyPolicy.default
        policy.excludedBundleIDs.formUnion(Self.extraExcludedBundleIDs.union(excludedAdditions).union([CaptureGuard.ownBundleID]))
        policy.sensitiveBundleIDs.formUnion(sensitiveAdditions)
        policy.profile = safetyProfile
        policy.declaresMessaging = AppCategory.isSocial
        return policy
    }

    /// The app's stored settings, or the defaults where they are missing or invalid.
    public static func loadAppSettings() -> SharedSettings {
        guard let defaults = UserDefaults(suiteName: domain) else { return SharedSettings() }
        return load(from: defaults)
    }

    public static func load(from defaults: UserDefaults) -> SharedSettings {
        var picked: [String] = []
        func number(_ key: String) -> Double? {
            // A Bool is an NSNumber too: not a number setting.
            guard let value = defaults.object(forKey: key) as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() else { return nil }
            let double = value.doubleValue
            return double.isFinite ? double : nil
        }
        func taken<T>(_ key: String, _ value: T?) -> T? {
            if value != nil { picked.append(key) }
            return value
        }
        let seconds = taken(Key.maxSeconds, number(Key.maxSeconds).flatMap { secondsRange.contains($0) ? $0 : nil })
        let cap = taken(Key.monthlyCapUSD, number(Key.monthlyCapUSD).flatMap { monthlyCapRange.contains($0) ? $0 : nil })
        func bundleIDs(_ key: String) -> Set<String> {
            guard let list = defaults.object(forKey: key) as? [String] else { return [] }
            let ids = Set(list.compactMap(normalizedBundleID))
            if !ids.isEmpty { picked.append(key) }
            return ids
        }
        let excluded = bundleIDs(Key.excludedAdditions)
        let sensitive = bundleIDs(Key.sensitiveAdditions)
        // Only a real Bool: a stored number 1 is not a switch.
        func flag(_ key: String) -> Bool? {
            taken(key, (defaults.object(forKey: key) as? NSNumber).flatMap { value -> Bool? in
                CFGetTypeID(value) == CFBooleanGetTypeID() ? value.boolValue : nil
            })
        }
        let spoken = flag(Key.spokenReplies)
        let quick = flag(Key.quickReaction)
        let profile = taken(Key.safetyProfile, (defaults.object(forKey: Key.safetyProfile) as? String).flatMap(SafetyProfile.init(rawValue:)))
        return SharedSettings(
            limits: RunLimits(maxSeconds: seconds ?? RunLimits().maxSeconds),
            monthlyCapUSD: cap ?? MonthlySpend.defaultCapUSD,
            excludedAdditions: excluded, sensitiveAdditions: sensitive, pickedUp: picked,
            spokenReplies: spoken ?? defaultSpokenReplies, safetyProfile: profile ?? defaultSafetyProfile,
            quickReaction: quick ?? defaultQuickReaction
        )
    }

    /// The profile in words (`onlysky doctor`).
    public static func describe(_ profile: SafetyProfile) -> String {
        switch profile {
        case .relaxed: return "rilassato (chiede conferma solo per le azioni con conseguenze: pagare, inviare, eliminare…)"
        case .strict: return "rigoroso (tutte le regole di conferma)"
        }
    }

    /// The reply mode in words (`onlysky doctor`).
    public static func describeReplies(spoken: Bool) -> String {
        spoken ? "scritte sullo schermo e lette ad alta voce" : "solo scritte sullo schermo"
    }

    /// What is in effect whatever was stored (`onlysky doctor` prints these after `summary`).
    public var effectiveLines: [String] {
        ["profilo di sicurezza: \(Self.describe(safetyProfile))", "risposte: \(Self.describeReplies(spoken: spokenReplies))"]
    }

    /// What `onlysky doctor` shows: each value taken from the app's settings, or that defaults apply.
    public var summary: [String] {
        guard !pickedUp.isEmpty else { return ["nessuna impostazione dell'app trovata: valori predefiniti"] }
        var lines: [String] = []
        if pickedUp.contains(Key.maxSeconds) { lines.append("secondi per turno: \(Int(limits.maxSeconds))") }
        if pickedUp.contains(Key.monthlyCapUSD) { lines.append("tetto mensile: $\(String(format: "%.2f", monthlyCapUSD))") }
        if pickedUp.contains(Key.excludedAdditions) {
            lines.append("app escluse aggiunte: \(excludedAdditions.sorted().joined(separator: ", "))")
        }
        if pickedUp.contains(Key.sensitiveAdditions) {
            lines.append("app sensibili aggiunte: \(sensitiveAdditions.sorted().joined(separator: ", "))")
        }
        if pickedUp.contains(Key.safetyProfile) { lines.append("profilo di sicurezza scelto: \(safetyProfile.rawValue)") }
        if pickedUp.contains(Key.spokenReplies) { lines.append("risposte lette ad alta voce: \(spokenReplies ? "sì" : "no")") }
        if pickedUp.contains(Key.quickReaction) { lines.append("reazione mentre parli: \(quickReaction ? "sì" : "no")") }
        return lines
    }

    /// A bundle ID as the app accepts it: trimmed, 1…255 characters of letters, digits, `.`, `-`, `_`.
    public static func normalizedBundleID(_ raw: String) -> String? {
        let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, id.count <= 255 else { return nil }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_")
        guard id.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return id
    }
}
