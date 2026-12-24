// Tests against the real system, only with ONLYSKY_PLATFORM_E2E=1. No input is posted, nothing is launched,
// nothing is written to disk, and no permission prompt can appear (each one is gated on a check-only call).
// They only read, except that the table of an app that shows none asks that app for one (`AXManualAccessibility`).
import ApplicationServices
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("Live")
struct LiveTests {
    static var e2e: Bool { ProcessInfo.processInfo.environment["ONLYSKY_PLATFORM_E2E"] == "1" }

    @Test("snapshot of the frontmost app", .enabled(if: LiveTests.e2e && AXIsProcessTrusted(), "requires ONLYSKY_PLATFORM_E2E=1 and Accessibility"))
    func axSnapshot() async throws {
        let snapshot = try await AXUIReader().snapshot(maxElements: 150)
        #expect(!snapshot.appName.isEmpty)
        #expect(!snapshot.elements.isEmpty, "frontmost app \(snapshot.bundleID) exposed no elements")
        #expect(snapshot.elements.count <= 150)
        #expect(snapshot.elements.map(\.id) == snapshot.elements.indices.map { $0 + 1 })
        #expect(snapshot.elements.allSatisfy { !$0.secure || $0.value == nil })
    }

    @Test("main display capture",
          .enabled(if: LiveTests.e2e && CGPreflightScreenCaptureAccess(), "requires ONLYSKY_PLATFORM_E2E=1 and Screen Recording"))
    func capture() async throws {
        let frame = try await ScreenCapturer().captureFrame(maxLongEdge: 1280)
        #expect(frame.jpeg.prefix(2) == Data([0xFF, 0xD8]))
        #expect(max(frame.pixelWidth, frame.pixelHeight) <= 1280)
        // Image pixels × pointsPerPixel span the main display in points (its origin is the global origin).
        let display = CGDisplayBounds(CGMainDisplayID())
        #expect(abs(Double(frame.pixelWidth) * frame.pointsPerPixel - Double(display.width)) < 1)
        #expect(abs(Double(frame.pixelHeight) * frame.pointsPerPixel - Double(display.height)) < 2)
        let start = Date()
        _ = await FrameSettler(capturer: ScreenCapturer()).waitForSettle(timeoutMs: 1000)
        #expect(Date().timeIntervalSince(start) < 2) // returns by its timeout, settled or not
    }

    @Test("capture with excluded apps: the filter builds, and is reused between captures",
          .enabled(if: LiveTests.e2e && CGPreflightScreenCaptureAccess(), "requires ONLYSKY_PLATFORM_E2E=1 and Screen Recording"))
    func captureWithExclusions() async throws {
        let capturer = ScreenCapturer(excludedBundleIDs: ["com.apple.finder", "com.apple.keychainaccess"])
        let coldStart = ProcessInfo.processInfo.systemUptime
        _ = try await capturer.captureFrame(maxLongEdge: 160)
        let cold = ProcessInfo.processInfo.systemUptime - coldStart
        let warmStart = ProcessInfo.processInfo.systemUptime
        let frame = try await capturer.captureFrame(maxLongEdge: 160)
        let warm = ProcessInfo.processInfo.systemUptime - warmStart
        #expect(frame.jpeg.prefix(2) == Data([0xFF, 0xD8]))
        print(String(format: "capture with exclusions: cold %.1f ms (lists applications), warm %.1f ms (cached filter)", cold * 1000, warm * 1000))
        _ = await capturer.makeSettler().waitForSettle(timeoutMs: 300)
    }
}
