// The app and `onlysky run` read the same settings: the app's keys are Kit's `SharedSettings` constants, and
// those constants are still exactly the strings the app has always stored (no stored data is orphaned).
import Foundation
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

@Suite("Settings shared with the CLI")
@MainActor
struct SharedSettingsKeysTests {
    @Test("Every shared key is Kit's constant and the string already stored on disk")
    func keys() {
        let pairs: [(app: String, kit: String, stored: String)] = [
            (PreferenceKey.maxSeconds, SharedSettings.Key.maxSeconds, "limits.maxSeconds"),
            (PreferenceKey.monthlyCapUSD, SharedSettings.Key.monthlyCapUSD, "limits.monthlyCapUSD"),
            (PreferenceKey.excludedAdditions, SharedSettings.Key.excludedAdditions, "excludedBundleIDs.additions"),
            (PreferenceKey.sensitiveAdditions, SharedSettings.Key.sensitiveAdditions, "sensitiveBundleIDs.additions"),
            (PreferenceKey.quickReaction, SharedSettings.Key.quickReaction, "listening.quickReaction"),
        ]
        for pair in pairs {
            #expect(pair.app == pair.kit)
            #expect(pair.app == pair.stored)
        }
        #expect(AppPreferences.bundleIdentifier == SharedSettings.domain)
        #expect(SharedSettings.domain == "local.onlysky.app")
        #expect(SettingsModel.ownBundleID == SharedSettings.domain)
    }

    @Test("Same valid ranges and the same always-excluded password managers")
    func rangesAndLists() {
        #expect(SettingsModel.secondsRange == SharedSettings.secondsRange)
        #expect(SettingsModel.monthlyCapRange == SharedSettings.monthlyCapRange)
        #expect(SettingsModel.appExcludedAdditions == SharedSettings.extraExcludedBundleIDs)
        #expect(SettingsModel.appExcludedAdditions.contains("com.agilebits.onepassword4"))
        for raw in ["  com.example.app ", "", "a b", String(repeating: "x", count: 256), "com.esempio.àpp"] {
            #expect(SettingsModel.normalizedBundleID(raw) == SharedSettings.normalizedBundleID(raw), "\(raw)")
        }
    }

    @Test("What the app stores, in the app's format, is what Kit's reader would take")
    func formats() {
        let store = InMemoryPreferences()
        let settings = SettingsModel(store: store)
        settings.setMaxSeconds(240)
        _ = settings.setMonthlyCap(42.5)
        _ = settings.addExcluded("com.esempio.chat")
        #expect((store.object(forKey: SharedSettings.Key.maxSeconds) as? NSNumber)?.doubleValue == 240)
        #expect((store.object(forKey: SharedSettings.Key.monthlyCapUSD) as? NSNumber)?.doubleValue == 42.5)
        #expect(store.object(forKey: SharedSettings.Key.excludedAdditions) as? [String] == ["com.esempio.chat"])
    }
}
