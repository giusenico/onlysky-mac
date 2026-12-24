// Capture exclusions: which applications' windows never reach a screen capture.
// Pure logic only; nothing here captures the screen.
import CoreGraphics
import Foundation
import Testing
@testable import OnlySkyPlatform

@Suite("CaptureExclusion")
struct CaptureExclusionTests {
    static let apps = [
        ShareableApp(bundleID: "com.1password.1password", pid: 10),
        ShareableApp(bundleID: "com.1password.1password.helper", pid: 11),
        ShareableApp(bundleID: "com.1password.1password2", pid: 12),
        ShareableApp(bundleID: "com.apple.keychainaccess", pid: 13),
        ShareableApp(bundleID: "com.apple.Safari", pid: 14),
        ShareableApp(bundleID: "", pid: 15),
        ShareableApp(bundleID: "local.onlysky.app", pid: 99),
    ]

    @Test("an exact bundle ID match is excluded, others are not")
    func exact() {
        #expect(CaptureExclusion.excludedPIDs(Self.apps, excluding: ["com.apple.keychainaccess"]) == [13])
    }

    @Test("matching ignores case, on both sides")
    func caseInsensitive() {
        #expect(CaptureExclusion.excludedPIDs(Self.apps, excluding: ["COM.Apple.KeychainAccess"]) == [13])
        #expect(CaptureExclusion.excludedPIDs(Self.apps, excluding: ["com.apple.safari"]) == [14])
    }

    @Test("helper processes whose bundle ID extends an excluded one after a dot are excluded too")
    func helpers() {
        #expect(CaptureExclusion.excludedPIDs(Self.apps, excluding: ["com.1password.1password"]) == [10, 11])
    }

    @Test("a longer name without a dot boundary is a different app")
    func noDotBoundary() {
        #expect(!CaptureExclusion.isExcluded(bundleID: "com.1password.1password2", by: ["com.1password.1password"]))
        #expect(!CaptureExclusion.isExcluded(bundleID: "com.apple", by: ["com.apple.keychainaccess"]))
    }

    @Test("an empty set excludes nothing; empty and blank entries are ignored")
    func empty() {
        #expect(CaptureExclusion.excludedPIDs(Self.apps, excluding: []).isEmpty)
        #expect(CaptureExclusion.excludedPIDs(Self.apps, excluding: ["", "  "]).isEmpty)
        #expect(CaptureExclusion.normalize([" COM.Apple.KeychainAccess ", "", "  "]) == ["com.apple.keychainaccess"])
    }

    @Test("apps without a bundle ID are never matched by an entry")
    func noBundleID() {
        #expect(!CaptureExclusion.isExcluded(bundleID: "", by: ["com.apple.safari"]))
    }

    @Test("OnlySky's own process is excluded by pid when asked, independent of the set")
    func ownProcess() {
        #expect(CaptureExclusion.excludedPIDs(Self.apps, excluding: [], ownPID: 99) == [99])
        #expect(CaptureExclusion.excludedPIDs(Self.apps, excluding: ["com.apple.safari"], ownPID: 99) == [14, 99])
        #expect(CaptureExclusion.excludedPIDs(Self.apps, excluding: [], ownPID: nil).isEmpty)
    }
}

@Suite("ExclusionFilterCache")
struct ExclusionFilterCacheTests {
    @Test("a filter is reused within its lifetime for the same display and exclusions")
    func reuse() {
        var cache = ExclusionFilterCache<String>(lifetime: 2)
        cache.store("f1", display: 1, exclusions: ["a"], now: 100)
        #expect(cache.filter(display: 1, exclusions: ["a"], now: 101.9) == "f1")
    }

    @Test("after 2 s the application list is resolved again")
    func expires() {
        var cache = ExclusionFilterCache<String>()
        #expect(cache.lifetime == 2)
        cache.store("f1", display: 1, exclusions: ["a"], now: 100)
        #expect(cache.filter(display: 1, exclusions: ["a"], now: 102) == nil)
    }

    @Test("changing the excluded set invalidates the filter")
    func exclusionsChange() {
        var cache = ExclusionFilterCache<String>()
        cache.store("f1", display: 1, exclusions: ["a"], now: 100)
        #expect(cache.filter(display: 1, exclusions: ["a", "b"], now: 100.1) == nil)
        #expect(cache.filter(display: 1, exclusions: [], now: 100.1) == nil)
    }

    @Test("another main display invalidates the filter")
    func displayChange() {
        var cache = ExclusionFilterCache<String>()
        cache.store("f1", display: 1, exclusions: [], now: 100)
        #expect(cache.filter(display: 2, exclusions: [], now: 100.1) == nil)
    }

    @Test("a filter resolved from an application list read before an invalidation is not kept")
    func staleResolution() {
        var cache = ExclusionFilterCache<String>()
        let generation = cache.generation          // resolution starts
        cache.invalidate()                         // an app launches meanwhile
        let storedOld = cache.store("old", display: 1, exclusions: [], now: 100, resolvedAt: generation)
        #expect(!storedOld)
        #expect(cache.filter(display: 1, exclusions: [], now: 100.1) == nil)
        let storedNew = cache.store("new", display: 1, exclusions: [], now: 100.2, resolvedAt: cache.generation)
        #expect(storedNew)
        #expect(cache.filter(display: 1, exclusions: [], now: 100.3) == "new")
    }

    @Test("invalidate() drops the filter (an app was launched)")
    func invalidate() {
        var cache = ExclusionFilterCache<String>()
        cache.store("f1", display: 1, exclusions: [], now: 100)
        cache.invalidate()
        #expect(cache.filter(display: 1, exclusions: [], now: 100.1) == nil)
    }
}

@Suite("ScreenCapturer exclusions (no capture)")
struct ScreenCapturerExclusionAPITests {
    @Test("the excluded set is given at creation, normalized, and can be replaced")
    func setAndReplace() {
        let capturer = ScreenCapturer(excludedBundleIDs: ["COM.Apple.KeychainAccess", " "])
        #expect(capturer.excludedBundleIDs == ["com.apple.keychainaccess"])
        capturer.setExcludedBundleIDs(["com.1password.1password"])
        #expect(capturer.excludedBundleIDs == ["com.1password.1password"])
        capturer.setExcludedBundleIDs([])
        #expect(capturer.excludedBundleIDs.isEmpty)
    }

    @Test("the existing initializers still work, with nothing excluded but OnlySky itself")
    func existingInitializers() {
        #expect(ScreenCapturer().excludedBundleIDs.isEmpty)
        #expect(ScreenCapturer().excludesOwnWindows)
        #expect(ScreenCapturer(jpegQuality: 0.5, excludesOwnWindows: false).excludedBundleIDs.isEmpty)
    }

    @Test("the settler made by a capturer captures through that same capturer, so with its exclusions")
    func settlerSharesCapturer() {
        let capturer = ScreenCapturer(excludedBundleIDs: ["com.apple.keychainaccess"])
        let settler = capturer.makeSettler()
        #expect((settler.capturer as AnyObject) === capturer)
    }
}
