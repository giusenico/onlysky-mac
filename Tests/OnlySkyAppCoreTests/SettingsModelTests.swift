// Settings: defaults, the excluded/sensitive floors, "agisci" reset at launch, persistence.
import Combine
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import OnlySkyPlatform
import Testing
@testable import OnlySkyAppCore

@Suite("Settings model")
@MainActor
struct SettingsModelTests {
    @Test("Defaults: dry-run, limit 300 s, replies written (not spoken), relaxed confirmations, right Option")
    func defaults() {
        let settings = SettingsModel(store: freshStore())
        #expect(settings.mode == .dryRun)
        #expect(settings.limits == RunLimits(maxSeconds: 300))
        #expect(settings.limits.maxUSD == nil)   // no spend limit per task
        #expect(!settings.spokenReplies)
        #expect(settings.safetyProfile == .relaxed)
        #expect(settings.talkKey == .rightOption)
        #expect(settings.talkKey.rawValue == 61)
        #expect(!settings.rememberAct)
    }

    @Test("Excluded defaults: Core's password managers and Keychain Access, plus the app's additions")
    func excludedDefaults() {
        let settings = SettingsModel(store: freshStore())
        #expect(settings.excludedBundleIDs.isSuperset(of: SafetyPolicy.defaultExcludedBundleIDs))
        #expect(settings.excludedBundleIDs.contains("com.apple.keychainaccess"))
        #expect(settings.excludedBundleIDs.isSuperset(of: SettingsModel.appExcludedAdditions))
        #expect(!SettingsModel.appExcludedAdditions.isEmpty)
        #expect(settings.sensitiveBundleIDs == SafetyPolicy.defaultSensitiveBundleIDs)
    }

    @Test("Excluded and sensitive defaults cannot be removed; user additions can")
    func floors() {
        let settings = SettingsModel(store: freshStore())
        for id in SafetyPolicy.defaultExcludedBundleIDs {
            #expect(!settings.removeExcluded(id))
            #expect(settings.excludedBundleIDs.contains(id))
            #expect(settings.isLockedExcluded(id))
        }
        for id in SafetyPolicy.defaultSensitiveBundleIDs {
            #expect(!settings.removeSensitive(id))
            #expect(settings.sensitiveBundleIDs.contains(id))
        }
        #expect(settings.addExcluded("com.example.bank"))
        #expect(settings.excludedBundleIDs.contains("com.example.bank"))
        #expect(!settings.isLockedExcluded("com.example.bank"))
        #expect(settings.removeExcluded("com.example.bank"))
        #expect(!settings.excludedBundleIDs.contains("com.example.bank"))
        #expect(settings.addSensitive("com.example.notes"))
        #expect(settings.removeSensitive("com.example.notes"))
    }

    @Test("Bundle IDs are trimmed and validated; junk is refused")
    func bundleIDValidation() {
        let settings = SettingsModel(store: freshStore())
        #expect(settings.addExcluded("  com.example.vault \n"))
        #expect(settings.excludedBundleIDs.contains("com.example.vault"))
        #expect(!settings.addExcluded(""))
        #expect(!settings.addExcluded("   "))
        #expect(!settings.addExcluded("com example"))
        #expect(!settings.addExcluded("com/example"))
        #expect(!settings.addExcluded(String(repeating: "a", count: 300)))
    }

    @Test("A stored list that lacks the defaults (tampered) loads with the defaults restored")
    func tamperedStoreRestoresFloor() {
        let store = freshStore()
        store.set(["com.example.only"], forKey: PreferenceKey.excludedAdditions)
        store.set([String](), forKey: PreferenceKey.sensitiveAdditions)
        let settings = SettingsModel(store: store)
        #expect(settings.excludedBundleIDs.isSuperset(of: SafetyPolicy.defaultExcludedBundleIDs))
        #expect(settings.excludedBundleIDs.contains("com.example.only"))
        #expect(settings.sensitiveBundleIDs.isSuperset(of: SafetyPolicy.defaultSensitiveBundleIDs))
    }

    @Test("Additions persist across launches")
    func additionsPersist() {
        let store = freshStore()
        let first = SettingsModel(store: store)
        first.addExcluded("com.example.bank")
        first.addSensitive("com.example.crm")
        first.setSpokenReplies(true)
        first.setTalkKey(.rightControl)
        first.setMaxSeconds(60)
        let second = SettingsModel(store: store)
        #expect(second.excludedBundleIDs.contains("com.example.bank"))
        #expect(second.sensitiveBundleIDs.contains("com.example.crm"))
        #expect(second.spokenReplies)
        #expect(second.talkKey == .rightControl)
        #expect(second.limits.maxSeconds == 60)
    }

    @Test("OnlySky excludes itself: its own bundle id is a locked exclusion, also in the session's policy")
    func excludesItself() {
        #expect(SettingsModel.ownBundleID == "local.onlysky.app")
        #expect(SettingsModel.lockedExcludedBundleIDs.contains("local.onlysky.app"))
        let store = freshStore()
        store.set([String](), forKey: PreferenceKey.excludedAdditions)
        let settings = SettingsModel(store: store)
        #expect(settings.excludedBundleIDs.contains("local.onlysky.app"))
        #expect(settings.isLockedExcluded("local.onlysky.app"))
        #expect(!settings.removeExcluded("local.onlysky.app"))
        #expect(!settings.addExcluded("local.onlysky.app"))   // already there
        #expect(settings.configuration.policy.excludedBundleIDs.contains("local.onlysky.app"))
    }

    @Test("Talk keys: right Option (default) or right Control; never right ⌘")
    func talkKeyChoices() {
        #expect(TalkKeyChoice.allCases == [.rightOption, .rightControl])
        #expect(TalkKeyChoice(rawValue: 54) == nil)
        #expect(TalkKeyChoice.allCases.allSatisfy { $0.rawValue != 54 && $0.rawValue != 55 })
    }

    @Test("A stored right ⌘ talk key (older version) is migrated to right Option and saved")
    func rightCommandMigrated() {
        let store = freshStore()
        store.set(54, forKey: PreferenceKey.talkKeyCode)
        let settings = SettingsModel(store: store)
        #expect(settings.talkKey == .rightOption)
        #expect(store.object(forKey: PreferenceKey.talkKeyCode) as? Int == 61)
        #expect(settings.configuration.talkKeyCode == 61)
        store.set(9999, forKey: PreferenceKey.talkKeyCode)
        #expect(SettingsModel(store: store).talkKey == .rightOption)
    }

    @Test("Switching to 'agisci' the first time needs the one-time explanation")
    func actNeedsExplanationOnce() {
        let settings = SettingsModel(store: freshStore())
        #expect(settings.requestMode(.act) == .needsExplanation)
        #expect(settings.mode == .dryRun)
        settings.confirmActAfterExplanation()
        #expect(settings.mode == .act)
        #expect(settings.requestMode(.dryRun) == .applied)
        #expect(settings.mode == .dryRun)
        #expect(settings.requestMode(.act) == .applied)   // explained once, not again
        #expect(settings.mode == .act)
    }

    @Test("The explanation is remembered across launches")
    func explanationPersists() {
        let store = freshStore()
        let first = SettingsModel(store: store)
        _ = first.requestMode(.act)
        first.confirmActAfterExplanation()
        let second = SettingsModel(store: store)
        #expect(second.requestMode(.act) == .applied)
    }

    @Test("'agisci' resets to dry-run at every launch unless 'ricorda' is ticked")
    func actResetsAtLaunch() {
        let store = freshStore()
        let first = SettingsModel(store: store)
        _ = first.requestMode(.act)
        first.confirmActAfterExplanation()
        #expect(first.mode == .act)

        let second = SettingsModel(store: store)
        #expect(second.mode == .dryRun)

        _ = second.requestMode(.act)
        second.setRememberAct(true)
        let third = SettingsModel(store: store)
        #expect(third.mode == .act)
        #expect(third.rememberAct)

        third.setRememberAct(false)
        let fourth = SettingsModel(store: store)
        #expect(fourth.mode == .dryRun)
    }

    @Test("A garbage stored mode loads as dry-run")
    func garbageModeIsDryRun() {
        let store = freshStore()
        store.set("yolo", forKey: PreferenceKey.mode)
        store.set(true, forKey: PreferenceKey.rememberAct)
        #expect(SettingsModel(store: store).mode == .dryRun)
    }

    @Test("Limits are clamped to sane ranges")
    func limitsClamped() {
        let settings = SettingsModel(store: freshStore())
        settings.setMaxSeconds(1)
        #expect(settings.limits.maxSeconds == SettingsModel.secondsRange.lowerBound)
        settings.setMaxSeconds(.nan)
        #expect(settings.limits.maxSeconds == 300)
        settings.setMaxSeconds(420)
        #expect(settings.limits.maxSeconds == 420)
    }

    @Test("The sound of the panel: on by default, kept, and no session is rebuilt for it")
    func approvalSound() {
        let store = InMemoryPreferences()
        let settings = SettingsModel(store: store)
        var changes = 0
        let token = settings.changes.sink { changes += 1 }
        #expect(settings.approvalSound)
        settings.setApprovalSound(false)
        #expect(!settings.approvalSound && !SettingsModel(store: store).approvalSound)
        settings.setApprovalSound(true)
        #expect(SettingsModel(store: store).approvalSound && changes == 0)
        token.cancel()
    }

    @Test("The voice of the alerts: on by default, kept, known at once to the session that is there, and none is rebuilt for it")
    func alertVoice() {
        let store = InMemoryPreferences()
        let settings = SettingsModel(store: store), choices = settings.alertChoices
        var changes = 0
        let token = settings.changes.sink { changes += 1 }
        #expect(settings.alertVoice && choices.isVoiceOn && choices.isSoundOn)
        settings.setAlertVoice(false)
        #expect(!settings.alertVoice && !choices.isVoiceOn && choices.isSoundOn && !SettingsModel(store: store).alertChoices.isVoiceOn)
        settings.setApprovalSound(false)
        settings.setAlertVoice(true)
        #expect(choices.isVoiceOn && !choices.isSoundOn && SettingsModel(store: store).alertVoice && changes == 0)
        token.cancel()
    }

    @Test("Every persisted change notifies (so the session is rebuilt); no-ops do not")
    func changesNotify() {
        let settings = SettingsModel(store: freshStore())
        var count = 0
        let token = settings.changes.sink { count += 1 }
        settings.setSpokenReplies(true)
        settings.setMaxSeconds(180)
        _ = settings.addExcluded("com.example.x")
        _ = settings.removeExcluded("com.apple.keychainaccess")   // refused: no change
        _ = settings.requestMode(.act)                           // needs explanation: no change
        #expect(count == 3)
        withExtendedLifetime(token) {}
    }

    @Test("A chat app no list knows is one by its own word, in the app as in the command line")
    func declaredChats() {
        let messages = "com.apple.MobileSMS"
        #expect(SettingsModel(store: freshStore()).configuration.policy.declaresMessaging(messages) == SharedSettings().policy.declaresMessaging(messages))
        #expect(SettingsModel(store: freshStore()).configuration.policy.declaresMessaging(messages) == AppCategory.isSocial(messages))
    }

    @Test("The session configuration carries mode, limits, policy sets and profile, spoken replies and talk key")
    func configuration() {
        let settings = SettingsModel(store: freshStore())
        settings.addExcluded("com.example.bank")
        settings.setSpokenReplies(true)
        let configuration = settings.configuration
        #expect(configuration.mode == .dryRun)
        #expect(configuration.limits == RunLimits())
        #expect(configuration.policy.excludedBundleIDs.contains("com.example.bank"))
        #expect(configuration.policy.excludedBundleIDs.isSuperset(of: SafetyPolicy.defaultExcludedBundleIDs))
        #expect(configuration.policy.sensitiveBundleIDs == SafetyPolicy.defaultSensitiveBundleIDs)
        #expect(configuration.policy.messagingBundleIDs == SafetyPolicy.defaultMessagingBundleIDs)
        // Core derives the decider threshold from the profile (relaxed by default).
        #expect(configuration.policy.riskThreshold == SafetyProfile.relaxed.riskThreshold)
        #expect(configuration.spokenReplies)
        #expect(configuration.safetyProfile == .relaxed)
        #expect(configuration.talkKeyCode == 61)
    }
}

@Suite("Less permissive configurations")
struct LessPermissiveTests {
    private let base = SessionConfiguration(
        mode: .act, limits: RunLimits(maxSeconds: 120),
        excludedBundleIDs: ["a"], sensitiveBundleIDs: ["s"], spokenReplies: true, talkKeyCode: 61
    )

    @Test("agisci → dry-run, a lower limit, an added exclusion or sensitive app are less permissive")
    func restrictions() {
        var config = base
        config.mode = .dryRun
        #expect(config.isLessPermissive(than: base))
        config = base
        config.limits = RunLimits(maxSeconds: 60)
        #expect(config.isLessPermissive(than: base))
        config = base
        config.excludedBundleIDs.insert("b")
        #expect(config.isLessPermissive(than: base))
        config = base
        config.sensitiveBundleIDs.insert("t")
        #expect(config.isLessPermissive(than: base))
    }

    @Test("More permissive or neutral changes are not (they may wait for the debounce)")
    func notRestrictions() {
        #expect(!base.isLessPermissive(than: base))
        var config = base
        config.limits = RunLimits(maxSeconds: 300)
        #expect(!config.isLessPermissive(than: base))
        config = base
        config.spokenReplies = false
        config.talkKeyCode = 62
        #expect(!config.isLessPermissive(than: base))
        var dryRun = base
        dryRun.mode = .dryRun
        var act = dryRun
        act.mode = .act
        #expect(!act.isLessPermissive(than: dryRun))
        config = base
        config.excludedBundleIDs = []
        #expect(!config.isLessPermissive(than: base))
    }

    @Test("A mixed change that restricts anything counts as less permissive")
    func mixed() {
        var config = base
        config.limits = RunLimits(maxSeconds: 60)
        config.spokenReplies = false
        #expect(config.isLessPermissive(than: base))
    }
}

@Suite("API key model")
@MainActor
struct APIKeyModelTests {
    static let secret = "sk-ant-api03-TEST-ONLY-not-a-real-key-000"

    @Test("Status comes from `contains` only: the value is never read")
    func statusUsesContains() {
        let store = FakeSecretStore()
        let absent = APIKeyModel(store: store)
        #expect(absent.status == .absent)
        #expect(absent.statusText == "assente")
        store.values[APIKeyModel.defaultKeyName] = Self.secret
        absent.refresh()
        #expect(absent.status == .present)
        #expect(absent.statusText == "presente")
        #expect(store.readCount == 0)
        #expect(store.containsCount >= 2)
    }

    @Test("Save writes the trimmed key under Kit's account name, clears the field, notifies")
    func saveWritesAndClears() {
        let store = FakeSecretStore()
        let model = APIKeyModel(store: store)
        var changes = 0
        model.onChange = { changes += 1 }
        model.draft = "  \(Self.secret)\n"
        model.save()
        #expect(store.writes.count == 1)
        #expect(store.writes.first?.name == "anthropic-api-key")
        #expect(store.writes.first?.value == Self.secret)
        #expect(model.draft.isEmpty)
        #expect(model.status == .present)
        #expect(changes == 1)
        #expect(store.readCount == 0)
    }

    @Test("After save no stored property of the model holds the key")
    func keyNotRetained() {
        let model = APIKeyModel(store: FakeSecretStore())
        model.draft = Self.secret
        model.save()
        // Everything but the store itself (the fake Keychain, which is where the key belongs).
        let children = Mirror(reflecting: model).children.filter { $0.label != "store" }
        #expect(children.count >= 3)
        let strings = children.flatMap { allStrings(in: $0.value) }
        #expect(!strings.contains { $0.contains("TEST-ONLY") })
        #expect(!(model.message ?? "").contains("TEST-ONLY"))
    }

    @Test("An empty field saves nothing")
    func emptyNotSaved() {
        let store = FakeSecretStore()
        let model = APIKeyModel(store: store)
        var changes = 0
        model.onChange = { changes += 1 }
        model.draft = "   "
        model.save()
        #expect(store.writes.isEmpty)
        #expect(changes == 0)
        #expect(model.message != nil)
    }

    @Test("A failed write clears the field too and reports without the value")
    func failedWrite() {
        let store = FakeSecretStore()
        store.writeError = FakeKeychainError()
        let model = APIKeyModel(store: store)
        model.draft = Self.secret
        model.save()
        #expect(model.draft.isEmpty)
        #expect(model.status == .absent)
        #expect(model.message?.contains("OSStatus") == true)
        #expect(!(model.message ?? "").contains("TEST-ONLY"))
    }

    @Test("Kit's key cache is forgotten right after a save and after a removal, before the session is rebuilt")
    func forgetsCachedKey() {
        let store = FakeSecretStore()
        var log: [String] = []
        let model = APIKeyModel(store: store, forgetCachedKey: { log.append("forget") })
        model.onChange = { log.append("rebuild") }
        model.draft = Self.secret
        model.save()
        #expect(log == ["forget", "rebuild"])
        model.remove()
        #expect(log == ["forget", "rebuild", "forget", "rebuild"])
    }

    @Test("A failed save, or an empty field, does not touch Kit's key cache")
    func failedSaveKeepsCache() {
        let store = FakeSecretStore()
        store.writeError = FakeKeychainError()
        var forgets = 0
        let model = APIKeyModel(store: store, forgetCachedKey: { forgets += 1 })
        model.draft = Self.secret
        model.save()
        #expect(forgets == 0)
        model.draft = "  "
        model.save()
        #expect(forgets == 0)
    }

    @Test("Remove deletes the key and notifies")
    func remove() {
        let store = FakeSecretStore()
        store.values[APIKeyModel.defaultKeyName] = Self.secret
        let model = APIKeyModel(store: store)
        var changes = 0
        model.onChange = { changes += 1 }
        model.remove()
        #expect(store.deletes == ["anthropic-api-key"])
        #expect(model.status == .absent)
        #expect(changes == 1)
        #expect(store.readCount == 0)
    }
}
