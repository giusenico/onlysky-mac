// N3: the CLI reads the owner's app settings (same keys and formats as the app), read-only, never the mode;
// additions never remove a default; out-of-range or malformed values give the defaults. An injected
// UserDefaults suite: the real app domain is never touched.
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("Shared app settings")
struct SharedSettingsTests {
    private func suite(_ values: [String: Any]) -> (UserDefaults, String) {
        let name = "OnlySkyKitTests-settings-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        for (key, value) in values { defaults.set(value, forKey: key) }
        return (defaults, name)
    }

    @Test("Valid stored values are taken: limits, monthly cap, excluded and sensitive additions")
    func validValues() {
        let (defaults, name) = suite([
            SharedSettings.Key.maxSeconds: 300.0,
            SharedSettings.Key.monthlyCapUSD: 250.0,
            SharedSettings.Key.excludedAdditions: ["com.example.vault", "  com.example.notes  "],
            SharedSettings.Key.sensitiveAdditions: ["com.example.bank"],
            "mode": "act",
            // What earlier versions stored: a run has no limit on its actions any more.
            "limits.maxSteps": 40,
        ])
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = SharedSettings.load(from: defaults)

        #expect(settings.limits == RunLimits(maxSeconds: 300))
        #expect(settings.monthlyCapUSD == 250)
        #expect(settings.excludedAdditions == ["com.example.vault", "com.example.notes"])
        #expect(settings.sensitiveAdditions == ["com.example.bank"])
        #expect(Set(settings.pickedUp).count == 4)
        // The policy adds, never removes.
        let policy = settings.policy
        #expect(policy.excludedBundleIDs.isSuperset(of: SafetyPolicy.defaultExcludedBundleIDs))
        #expect(policy.excludedBundleIDs.isSuperset(of: ["com.example.vault", "local.onlysky.app", "com.dashlane.Dashlane"]))
        #expect(policy.sensitiveBundleIDs.isSuperset(of: SafetyPolicy.defaultSensitiveBundleIDs.union(["com.example.bank"])))
        #expect(settings.summary.contains("tetto mensile: $250.00"))
    }

    @Test("Out of range, wrong type or junk → the defaults; bad bundle IDs dropped", arguments: [
        [SharedSettings.Key.maxSeconds: 5.0, SharedSettings.Key.monthlyCapUSD: 0.5] as [String: Any],
        [SharedSettings.Key.maxSeconds: true, SharedSettings.Key.monthlyCapUSD: 5_000.0],
        [SharedSettings.Key.excludedAdditions: "com.example.vault", SharedSettings.Key.sensitiveAdditions: ["bad id!", ""]],
    ])
    func invalidValues(_ values: [String: Any]) {
        let (defaults, name) = suite(values)
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = SharedSettings.load(from: defaults)

        #expect(settings.limits == RunLimits())
        #expect(settings.monthlyCapUSD == MonthlySpend.defaultCapUSD)
        #expect(settings.excludedAdditions.isEmpty && settings.sensitiveAdditions.isEmpty)
        #expect(settings.pickedUp.isEmpty)
        #expect(settings.summary == ["nessuna impostazione dell'app trovata: valori predefiniti"])
    }

    @Test("An empty domain: defaults, and the policy is still a superset of Core's")
    func emptyDomain() {
        let (defaults, name) = suite([:])
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = SharedSettings.load(from: defaults)
        #expect(settings == SharedSettings())
        #expect(settings.policy.excludedBundleIDs.isSuperset(of: SafetyPolicy.defaultExcludedBundleIDs.union(["local.onlysky.app"])))
    }

    @Test("Same keys and ranges as the app writes")
    func keysMatchTheApp() {
        #expect(SharedSettings.domain == "local.onlysky.app")
        #expect(SharedSettings.Key.maxSeconds == "limits.maxSeconds")
        #expect(SharedSettings.Key.monthlyCapUSD == "limits.monthlyCapUSD")
        #expect(SharedSettings.Key.excludedAdditions == "excludedBundleIDs.additions")
        #expect(SharedSettings.Key.sensitiveAdditions == "sensitiveBundleIDs.additions")
        #expect(SharedSettings.monthlyCapRange == 1...1000)
        #expect(SharedSettings.secondsRange == 10...600)
    }
}
