// OnlySkyAppCore — the user's settings: mode, talk key, run limits, the monthly spend cap, excluded and
// sensitive apps, spoken replies (off: replies are written on screen) and the confirmation profile.
//
// Safety floors: the excluded apps always include Core's defaults (password managers, Keychain Access), the
// app's additions and OnlySky itself; the sensitive apps always include Core's defaults. Neither can be
// removed, and only the user's additions are stored, so a tampered preference file cannot drop them.
// Excluding OnlySky covers its ordinary windows (settings, onboarding) only while OnlySky is the frontmost
// app. It does NOT cover the status-bar menu (opening it leaves the user's app frontmost) nor the
// non-activating approval panel: the menu refuses OnlySky's own synthetic input (`SelfInputGuard`), and the
// panel accepts only physical keystrokes (`ApprovalKeyClassifier`).
// "agisci" is reset to dry-run at every launch unless the user ticked "ricorda", and the first switch to it
// needs a one-time explanation (dry-run is the default).
import Combine
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import OnlySkyPlatform

/// The push-to-talk key (virtual key code of a right-hand modifier: right Option by default).
/// Never ⌘: pressing the talk key is a barge-in, and ⌘ is in every shortcut.
public enum TalkKeyChoice: Int, CaseIterable, Identifiable, Sendable {
    case rightOption = 61
    case rightControl = 62

    public static let `default` = TalkKeyChoice.rightOption

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .rightOption: return tr("⌥ Opzione destro", "⌥ Right Option")
        case .rightControl: return tr("⌃ Controllo destro", "⌃ Right Control")
        }
    }

    /// For hints: «⌥ destro».
    public var shortName: String {
        switch self {
        case .rightOption: return tr("⌥ destro", "right ⌥")
        case .rightControl: return tr("⌃ destro", "right ⌃")
        }
    }
}

/// Everything a session is built from.
public struct SessionConfiguration: Equatable, Sendable {
    public var mode: ExecutionMode
    public var limits: RunLimits
    public var excludedBundleIDs: Set<String>
    public var sensitiveBundleIDs: Set<String>
    /// Replies are also spoken (otherwise only written on screen).
    public var spokenReplies: Bool
    public var talkKeyCode: Int
    /// Kit's `SessionDependencies.monthlyCapUSD`.
    public var monthlyCapUSD: Double
    /// What is confirmed: important actions only (`relaxed`), or doubtful cases too (`strict`).
    public var safetyProfile: SafetyProfile
    /// Kit recognises commands while the owner speaks and starts after a very short pause.
    public var quickReaction: Bool

    public init(
        mode: ExecutionMode, limits: RunLimits, excludedBundleIDs: Set<String>, sensitiveBundleIDs: Set<String>,
        spokenReplies: Bool, talkKeyCode: Int, monthlyCapUSD: Double = MonthlySpend.defaultCapUSD,
        safetyProfile: SafetyProfile = .relaxed, quickReaction: Bool = SharedSettings.defaultQuickReaction
    ) {
        self.mode = mode
        self.limits = limits
        self.excludedBundleIDs = excludedBundleIDs
        self.sensitiveBundleIDs = sensitiveBundleIDs
        self.spokenReplies = spokenReplies
        self.talkKeyCode = talkKeyCode
        self.monthlyCapUSD = monthlyCapUSD
        self.safetyProfile = safetyProfile
        self.quickReaction = quickReaction
    }

    /// Core's policy with the user's excluded and sensitive apps and confirmation profile, and what each app says of itself; every other
    /// field keeps Core's default.
    public var policy: SafetyPolicy {
        var policy = SafetyPolicy(excludedBundleIDs: excludedBundleIDs, sensitiveBundleIDs: sensitiveBundleIDs, profile: safetyProfile)
        policy.declaresMessaging = AppCategory.isSocial
        return policy
    }

    /// Whether this configuration restricts anything `old` allowed: agisci → dry-run, any lower limit or
    /// monthly cap, any added excluded or sensitive app, asking in doubtful cases too. Such a change must
    /// reach the running session at once.
    public func isLessPermissive(than old: SessionConfiguration) -> Bool {
        if old.mode == .act, mode == .dryRun { return true }
        if old.safetyProfile == .relaxed, safetyProfile == .strict { return true }
        if limits.maxSeconds < old.limits.maxSeconds { return true }
        if monthlyCapUSD < old.monthlyCapUSD { return true }
        return !excludedBundleIDs.isSubset(of: old.excludedBundleIDs) || !sensitiveBundleIDs.isSubset(of: old.sensitiveBundleIDs)
    }
}

@MainActor
public final class SettingsModel: ObservableObject {
    public enum ModeRequest: Equatable, Sendable {
        case applied
        /// The one-time explanation of "agisci" must be shown first; call `confirmActAfterExplanation()`.
        case needsExplanation
    }

    public static let secondsRange = SharedSettings.secondsRange
    /// The monthly API spend cap, in dollars (default: Kit's `MonthlySpend.defaultCapUSD`).
    public static let monthlyCapRange = SharedSettings.monthlyCapRange
    public static var monthlyCapLabel: String { tr("Tetto mensile ($)", "Monthly limit ($)") }
    public static var monthlyCapHint: String {
        tr(
            "Da 1 a 1000 $. Un avviso all'80%; al tetto restano i comandi che il Mac fa da solo, come «apri Safari».",
            "From $1 to $1,000. You get a warning at 80%; at the limit, only what the Mac can do by itself still works, like “open Safari”."
        )
    }
    public static var monthlyCapRejectedText: String {
        tr("Valore non valido: scegli un tetto da 1 a 1000 $", "That amount isn’t valid: choose a limit from $1 to $1,000")
    }

    /// Password managers missing from Core's list (Kit's list, so the CLI excludes them too). A wrong id is
    /// harmless: it just never matches.
    public static let appExcludedAdditions = SharedSettings.extraExcludedBundleIDs

    /// OnlySky's own bundle id: always excluded, so a turn never operates OnlySky itself.
    public static let ownBundleID = SafetyPolicy.ownBundleID

    /// Never removable: Core's excluded defaults, the app's additions, and OnlySky itself.
    public static var lockedExcludedBundleIDs: Set<String> {
        SafetyPolicy.defaultExcludedBundleIDs.union(appExcludedAdditions).union([ownBundleID])
    }

    /// Never removable: Core's sensitive defaults (System Settings, Disk Utility, terminals…).
    public static var lockedSensitiveBundleIDs: Set<String> { SafetyPolicy.defaultSensitiveBundleIDs }

    @Published public private(set) var mode: ExecutionMode
    @Published public private(set) var rememberAct: Bool
    @Published public private(set) var limits: RunLimits
    @Published public private(set) var monthlyCapUSD: Double
    @Published public private(set) var excludedBundleIDs: Set<String>
    @Published public private(set) var sensitiveBundleIDs: Set<String>
    @Published public private(set) var spokenReplies: Bool
    @Published public private(set) var quickReaction: Bool
    @Published public private(set) var safetyProfile: SafetyProfile
    /// Not the session's: a change rebuilds nothing.
    @Published public private(set) var approvalSound: Bool
    @Published public private(set) var alertVoice: Bool
    public let alertChoices: AlertChoices
    @Published public private(set) var talkKey: TalkKeyChoice
    @Published public private(set) var typeShortcut: TypeShortcut
    /// Where the bar writes and how big. Not the session's: a change rebuilds nothing.
    @Published public private(set) var barLook: BarLook
    /// «Le tue preferenze», as written in the box. Read by each turn as it starts: a change rebuilds nothing.
    @Published public private(set) var preferencesText = ""
    /// The same list, shared by every session, which changes it in words.
    public private(set) lazy var ownerPreferences = OwnerPreferences(preferencesText.components(separatedBy: "\n")) { [weak self] _ in
        Task { @MainActor in self?.preferencesChangedInWords() }
    }
    /// How fast the pointer moves. Read at each action: a change rebuilds nothing.
    @Published public private(set) var pace: ActingPace
    public let paceInUse: PaceInUse
    public private(set) var actExplanationShown: Bool

    /// Fires after every change that affects the session (it must then be rebuilt).
    public var changes: AnyPublisher<Void, Never> { changeSubject.eraseToAnyPublisher() }

    private let store: PreferenceStoring
    private let changeSubject = PassthroughSubject<Void, Never>()
    private var excludedAdditions: Set<String>
    private var sensitiveAdditions: Set<String>

    public init(store: PreferenceStoring) {
        self.store = store
        let remember = store.object(forKey: PreferenceKey.rememberAct) as? Bool ?? false
        let storedMode = (store.object(forKey: PreferenceKey.mode) as? String).flatMap(ExecutionMode.init(rawValue:)) ?? .dryRun
        rememberAct = remember
        mode = remember ? storedMode : .dryRun
        actExplanationShown = store.object(forKey: PreferenceKey.actExplained) as? Bool ?? false

        limits = RunLimits(maxSeconds: Self.clampSeconds(store.object(forKey: PreferenceKey.maxSeconds) as? Double ?? RunLimits().maxSeconds))

        // An out-of-range or non-numeric stored cap (a tampered file) gets the default, not the nearest bound.
        let storedCap = (store.object(forKey: PreferenceKey.monthlyCapUSD) as? NSNumber)?.doubleValue
        monthlyCapUSD = storedCap.flatMap(Self.validMonthlyCap) ?? MonthlySpend.defaultCapUSD

        let storedExcluded = Set((store.object(forKey: PreferenceKey.excludedAdditions) as? [String] ?? []).compactMap(Self.normalizedBundleID))
        let storedSensitive = Set((store.object(forKey: PreferenceKey.sensitiveAdditions) as? [String] ?? []).compactMap(Self.normalizedBundleID))
        excludedAdditions = storedExcluded.subtracting(Self.lockedExcludedBundleIDs)
        sensitiveAdditions = storedSensitive.subtracting(Self.lockedSensitiveBundleIDs)
        excludedBundleIDs = Self.lockedExcludedBundleIDs.union(storedExcluded)
        sensitiveBundleIDs = Self.lockedSensitiveBundleIDs.union(storedSensitive)

        // New keys: an existing install starts with written replies and relaxed confirmations.
        spokenReplies = store.object(forKey: PreferenceKey.spokenReplies) as? Bool ?? SharedSettings.defaultSpokenReplies
        quickReaction = store.object(forKey: PreferenceKey.quickReaction) as? Bool ?? SharedSettings.defaultQuickReaction
        safetyProfile = (store.object(forKey: PreferenceKey.safetyProfile) as? String).flatMap(SafetyProfile.init(rawValue:))
            ?? SharedSettings.defaultSafetyProfile
        let (sound, voice) = (store.object(forKey: PreferenceKey.approvalSound) as? Bool ?? true, store.object(forKey: PreferenceKey.alertVoice) as? Bool ?? true)
        (approvalSound, alertVoice, alertChoices) = (sound, voice, AlertChoices(sound: sound, voice: voice))
        barLook = BarLook(
            place: (store.object(forKey: PreferenceKey.barPlace) as? String).flatMap(BarSlot.init(rawValue:)),
            size: (store.object(forKey: PreferenceKey.barTextSize) as? String).flatMap(BarTextSize.init(rawValue:)) ?? .standard
        )
        let storedPace = (store.object(forKey: PreferenceKey.pace) as? String).flatMap(ActingPace.init(rawValue:)) ?? .standard
        pace = storedPace
        paceInUse = PaceInUse(storedPace)
        preferencesText = OwnerPreferences.kept(store.object(forKey: PreferenceKey.ownerPreferences) as? [String] ?? []).joined(separator: "\n")
        typeShortcut = (store.object(forKey: PreferenceKey.typeShortcut) as? String).flatMap(TypeShortcut.init(rawValue:)) ?? .default
        // An unknown stored key (right ⌘ from an older version, or junk) becomes the default, saved at once.
        let storedTalkKey = store.object(forKey: PreferenceKey.talkKeyCode) as? Int
        talkKey = storedTalkKey.flatMap(TalkKeyChoice.init(rawValue:)) ?? .default
        if storedTalkKey != nil, storedTalkKey != talkKey.rawValue {
            store.set(talkKey.rawValue, forKey: PreferenceKey.talkKeyCode)
        }

        // The launch rule is persisted at once: "agisci" never survives a launch without "ricorda".
        store.set(mode.rawValue, forKey: PreferenceKey.mode)
    }

    public var configuration: SessionConfiguration {
        SessionConfiguration(
            mode: mode, limits: limits, excludedBundleIDs: excludedBundleIDs, sensitiveBundleIDs: sensitiveBundleIDs,
            spokenReplies: spokenReplies, talkKeyCode: talkKey.rawValue, monthlyCapUSD: monthlyCapUSD,
            safetyProfile: safetyProfile, quickReaction: quickReaction
        )
    }

    // MARK: - Mode

    public func requestMode(_ newMode: ExecutionMode) -> ModeRequest {
        if newMode == .act, !actExplanationShown { return .needsExplanation }
        setMode(newMode)
        return .applied
    }

    /// The user read the explanation and confirmed: remember that, and switch to "agisci".
    public func confirmActAfterExplanation() {
        actExplanationShown = true
        store.set(true, forKey: PreferenceKey.actExplained)
        setMode(.act)
    }

    public func setRememberAct(_ remember: Bool) {
        guard remember != rememberAct else { return }
        rememberAct = remember
        store.set(remember, forKey: PreferenceKey.rememberAct)
    }

    private func setMode(_ newMode: ExecutionMode) {
        guard newMode != mode else { return }
        mode = newMode
        store.set(newMode.rawValue, forKey: PreferenceKey.mode)
        changeSubject.send()
    }

    // MARK: - Limits, voice, talk key

    public func setMaxSeconds(_ seconds: Double) {
        let newLimits = RunLimits(maxSeconds: Self.clampSeconds(seconds))
        guard newLimits != limits else { return }
        limits = newLimits
        store.set(newLimits.maxSeconds, forKey: PreferenceKey.maxSeconds)
        changeSubject.send()
    }

    /// Refused (false, nothing changes) outside `monthlyCapRange` or when not a number; kept to the cent.
    @discardableResult
    public func setMonthlyCap(_ usd: Double) -> Bool {
        guard let valid = Self.validMonthlyCap(usd) else { return false }
        guard valid != monthlyCapUSD else { return true }
        monthlyCapUSD = valid
        store.set(valid, forKey: PreferenceKey.monthlyCapUSD)
        changeSubject.send()
        return true
    }

    public func setSpokenReplies(_ enabled: Bool) {
        guard enabled != spokenReplies else { return }
        spokenReplies = enabled
        store.set(enabled, forKey: PreferenceKey.spokenReplies)
        changeSubject.send()
    }

    public func setQuickReaction(_ enabled: Bool) {
        guard enabled != quickReaction else { return }
        quickReaction = enabled
        store.set(enabled, forKey: PreferenceKey.quickReaction)
        changeSubject.send()
    }

    public func setSafetyProfile(_ profile: SafetyProfile) {
        guard profile != safetyProfile else { return }
        safetyProfile = profile
        store.set(profile.rawValue, forKey: PreferenceKey.safetyProfile)
        changeSubject.send()
    }

    public func setApprovalSound(_ enabled: Bool) {
        guard enabled != approvalSound else { return }
        approvalSound = enabled
        alertChoices.set(sound: enabled)
        store.set(enabled, forKey: PreferenceKey.approvalSound)
    }

    public func setAlertVoice(_ enabled: Bool) {
        guard enabled != alertVoice else { return }
        alertVoice = enabled
        alertChoices.set(voice: enabled)
        store.set(enabled, forKey: PreferenceKey.alertVoice)
    }

    public func setTalkKey(_ key: TalkKeyChoice) {
        guard key != talkKey else { return }
        talkKey = key
        store.set(key.rawValue, forKey: PreferenceKey.talkKeyCode)
        changeSubject.send()
    }

    /// No session is built from it.
    public func setTypeShortcut(_ shortcut: TypeShortcut) {
        guard shortcut != typeShortcut else { return }
        typeShortcut = shortcut
        store.set(shortcut.rawValue, forKey: PreferenceKey.typeShortcut)
    }

    // MARK: - The bar

    public func setBarPlace(_ place: BarSlot?) { setBarLook(BarLook(place: place, size: barLook.size)) }

    public func setBarTextSize(_ size: BarTextSize) {
        var look = barLook
        look.size = size
        setBarLook(look)
    }

    /// Asked for in words: does it, and returns the line that says so.
    public func applyToBar(_ commands: [BarCommand], current: BarSlot?) -> String {
        let (look, said) = barLook.applying(commands, current: current)
        setBarLook(look)
        return said
    }

    private func setBarLook(_ look: BarLook) {
        guard look != barLook else { return }
        barLook = look
        if let place = look.place { store.set(place.rawValue, forKey: PreferenceKey.barPlace) } else { store.removeObject(forKey: PreferenceKey.barPlace) }
        store.set(look.size.rawValue, forKey: PreferenceKey.barTextSize)
    }

    // MARK: - Speed

    public func setPace(_ pace: ActingPace) {
        guard pace != self.pace else { return }
        self.pace = pace
        paceInUse.set(pace)
        store.set(pace.rawValue, forKey: PreferenceKey.pace)
    }

    /// Asked for in words: does it, and returns the line that says so.
    public func applyToPace(_ command: PaceCommand) -> String {
        let (pace, said) = pace.applying(command)
        setPace(pace)
        return said
    }

    // MARK: - The owner's preferences

    public func setPreferencesText(_ text: String) {
        preferencesText = OwnerPreferences.fitting(text)
        ownerPreferences.replace(with: preferencesText.components(separatedBy: "\n"))
        store.set(ownerPreferences.lines, forKey: PreferenceKey.ownerPreferences)
    }

    private func preferencesChangedInWords() {
        preferencesText = ownerPreferences.lines.joined(separator: "\n")
        store.set(ownerPreferences.lines, forKey: PreferenceKey.ownerPreferences)
    }

    // MARK: - Excluded and sensitive apps

    public func isLockedExcluded(_ id: String) -> Bool { Self.lockedExcludedBundleIDs.contains(id) }

    public func isLockedSensitive(_ id: String) -> Bool { Self.lockedSensitiveBundleIDs.contains(id) }

    @discardableResult
    public func addExcluded(_ raw: String) -> Bool {
        guard let id = Self.normalizedBundleID(raw), !excludedBundleIDs.contains(id) else { return false }
        excludedAdditions.insert(id)
        excludedBundleIDs.insert(id)
        store.set(excludedAdditions.sorted(), forKey: PreferenceKey.excludedAdditions)
        changeSubject.send()
        return true
    }

    /// Refused (false) for the defaults.
    @discardableResult
    public func removeExcluded(_ id: String) -> Bool {
        guard !isLockedExcluded(id), excludedAdditions.contains(id) else { return false }
        excludedAdditions.remove(id)
        excludedBundleIDs.remove(id)
        store.set(excludedAdditions.sorted(), forKey: PreferenceKey.excludedAdditions)
        changeSubject.send()
        return true
    }

    @discardableResult
    public func addSensitive(_ raw: String) -> Bool {
        guard let id = Self.normalizedBundleID(raw), !sensitiveBundleIDs.contains(id) else { return false }
        sensitiveAdditions.insert(id)
        sensitiveBundleIDs.insert(id)
        store.set(sensitiveAdditions.sorted(), forKey: PreferenceKey.sensitiveAdditions)
        changeSubject.send()
        return true
    }

    /// Refused (false) for the defaults.
    @discardableResult
    public func removeSensitive(_ id: String) -> Bool {
        guard !isLockedSensitive(id), sensitiveAdditions.contains(id) else { return false }
        sensitiveAdditions.remove(id)
        sensitiveBundleIDs.remove(id)
        store.set(sensitiveAdditions.sorted(), forKey: PreferenceKey.sensitiveAdditions)
        changeSubject.send()
        return true
    }

    /// Trimmed bundle id, or nil if empty, too long, or with characters a bundle id cannot have.
    public static func normalizedBundleID(_ raw: String) -> String? {
        let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, id.count <= 255 else { return nil }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_")
        guard id.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return id
    }

    // MARK: - Clamping

    /// The cap rounded to the cent, or nil when it is not a number or outside `monthlyCapRange`.
    static func validMonthlyCap(_ usd: Double) -> Double? {
        guard usd.isFinite, monthlyCapRange.contains(usd) else { return nil }
        return (usd * 100).rounded() / 100
    }

    static func clampSeconds(_ seconds: Double) -> Double {
        guard seconds.isFinite else { return RunLimits().maxSeconds }
        return min(max(seconds, secondsRange.lowerBound), secondsRange.upperBound)
    }
}
