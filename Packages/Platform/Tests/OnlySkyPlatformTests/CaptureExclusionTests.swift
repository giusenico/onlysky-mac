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

    @Test("each display has its own filter, and keeps it while another is looked at")
    func eachDisplay() {
        var cache = ExclusionFilterCache<String>()
        cache.store("f1", display: 1, exclusions: [], now: 100)
        #expect(cache.filter(display: 2, exclusions: [], now: 100.1) == nil)
        cache.store("f2", display: 2, exclusions: [], now: 100.1)
        #expect(cache.filter(display: 1, exclusions: [], now: 100.2) == "f1")
        #expect(cache.filter(display: 2, exclusions: [], now: 100.2) == "f2")
        // An app excluded meanwhile is left out of both.
        #expect(cache.filter(display: 1, exclusions: ["a"], now: 100.2) == nil)
        #expect(cache.filter(display: 2, exclusions: ["a"], now: 100.2) == nil)
        cache.invalidate()
        #expect(cache.filter(display: 1, exclusions: [], now: 100.2) == nil)
        #expect(cache.filter(display: 2, exclusions: [], now: 100.2) == nil)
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

/// The lists of applications a source asks for, one after the other.
private final class Listings: @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [Set<String>] = []
    private var fails = false
    var count: Int { lock.withLock { asked.count } }
    var exclusions: [Set<String>] { lock.withLock { asked } }
    func fail(_ on: Bool) { lock.withLock { fails = on } }

    func next(_ excluded: Set<String>) throws -> String {
        try lock.withLock {
            asked.append(excluded)
            if fails { throw FakeCaptureError.unavailable }
            return "f\(asked.count)"
        }
    }
}

@Suite("ExclusionFilterSource: the filter is ready before it is needed")
struct ExclusionFilterSourceTests {
    private let clock = FakeClock()
    private let listings = Listings()

    private func source(excluded: Set<String> = []) -> ExclusionFilterSource<String> {
        ExclusionFilterSource(excluded: excluded, now: { [clock] in clock.now }) { [listings] _, excluded in
            try listings.next(excluded)
        }
    }

    @Test("prepared ahead, the capture finds it: one listing in all")
    func preparedAhead() async throws {
        let source = source()
        _ = try await source.prepare(1)?.value
        #expect(listings.count == 1)
        #expect(try await source.filter(for: 1) == "f1")
        #expect(listings.count == 1)
    }

    @Test("a capture that comes while it is being built waits for that one, and does not list again")
    func joins() async throws {
        let source = source()
        let ahead = try #require(source.prepare(1))
        #expect(source.building(1) == ahead)
        // Another display has its own.
        #expect(source.building(2) != ahead)
    }

    @Test("a fresh one is not built again; one that would not last is, while the old still serves until its 2 s")
    func onlyWhenOld() async throws {
        let source = source()
        _ = try await source.filter(for: 1)
        clock.advance(0.9)
        #expect(source.prepare(1) == nil)
        clock.advance(0.2)
        _ = try await source.prepare(1)?.value
        #expect(listings.count == 2)
        // 2 s after the first listing, 0.9 after the second.
        clock.advance(0.9)
        #expect(try await source.filter(for: 1) == "f2")
        #expect(listings.count == 2)
        // Never older than 2 s, prepared or not.
        clock.advance(1.2)
        #expect(try await source.filter(for: 1) == "f3")
    }

    @Test("an application launched, or excluded, while it is being built: the next capture lists again")
    func launchedMeanwhile() async throws {
        let source = source(excluded: ["a"])
        let ahead = try #require(source.prepare(1))
        source.invalidate()
        #expect(source.building(1) != ahead)
        _ = try await ahead.value
        let before = try #require(source.prepare(2))
        source.setExcluded(["a", "b"])
        #expect(source.building(2) != before)
        // Its own listing, by number: the one before may be asked for later than it.
        let filter = try await source.filter(for: 2)
        #expect(Int(filter.dropFirst()).map { listings.exclusions[$0 - 1] } == ["a", "b"])
    }

    @Test("a listing that failed or never came back does not hold up the ones after it")
    func failure() async throws {
        let source = source()
        listings.fail(true)
        await #expect(throws: FakeCaptureError.self) { _ = try await source.prepare(1)?.value }
        listings.fail(false)
        #expect(try await source.filter(for: 1) == "f2")
        source.invalidate()
        let stuck = try #require(source.prepare(1))
        clock.advance(2.0)
        #expect(source.building(1) != stuck)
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
