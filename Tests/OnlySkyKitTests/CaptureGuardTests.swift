// Which apps are never captured: the frontmost-app refusal matches as Platform's capture filter does
// (case-insensitive, helper processes included), and the live capturer is built with the same set.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform
import Testing
@testable import OnlySkyKit

@Suite("Capture exclusions")
struct CaptureGuardTests {
    static let excluded: Set<String> = ["com.1password.1password", "Com.Apple.KeychainAccess", "local.onlysky.app"]

    @Test("Matches case-insensitively and covers helpers after a dot, not look-alike IDs", arguments: [
        ("com.1password.1password", true),
        ("COM.1PASSWORD.1PASSWORD", true),
        ("com.1password.1password.helper", true),
        ("com.apple.keychainaccess", true),
        ("local.onlysky.app.Settings", true),
        ("com.1password.1password2", false),
        ("com.1password", false),
        ("com.apple.TextEdit", false),
        ("", false),
    ])
    func matching(_ bundleID: String, _ expected: Bool) {
        #expect(CaptureGuard.isExcluded(bundleID, by: Self.excluded) == expected)
    }

    @Test("The frontmost refusal uses that matching (a helper window of an excluded app is refused)")
    func refusalUsesMatching() {
        let guardrail = CaptureGuard(excludedBundleIDs: Self.excluded, displays: { DisplayLayout([PlannerSample.mainDisplay]) })
        let helper = Sample.snapshot(app: "1Password", bundleID: "com.1password.1password.helper", elements: PlannerSample.elements)
        let editor = Sample.snapshot(app: "TextEdit", bundleID: "com.apple.TextEdit", elements: PlannerSample.elements)

        #expect(guardrail.refusal(for: helper)?.contains("app esclusa: nessuna cattura dello schermo") == true)
        #expect(guardrail.refusal(for: editor) == nil)
    }

    @Test("The live capturer gets the policy's excluded set plus OnlySky (building it captures nothing)")
    func capturerGetsPolicySet() {
        let policy = SafetyPolicy(excludedBundleIDs: ["Com.Example.Vault", "org.keepassxc.keepassxc"])
        let capturer = LiveComposition.makeCapturer(policy: policy)

        #expect(capturer.excludedBundleIDs == ["com.example.vault", "org.keepassxc.keepassxc", "local.onlysky.app"])
    }
}
