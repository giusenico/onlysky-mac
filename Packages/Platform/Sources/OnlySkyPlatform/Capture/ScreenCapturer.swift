import AppKit
import CoreGraphics
import Foundation
import OnlySkyContract
import ScreenCaptureKit

/// `ScreenCapturing` with ScreenCaptureKit: the main display, JPEG quality 0.7, long edge ≤
/// `maxLongEdge` pixels, cursor hidden. Left out of every capture: OnlySky's own
/// windows (HUD, ring), and the windows of every running app whose bundle ID is in
/// `excludedBundleIDs` — case-insensitive, helper processes included (see `CaptureExclusion`).
///
/// The application list is resolved again at least every 2 s, whenever the excluded set or the main
/// display changes, and as soon as an application is launched (NSWorkspace notification, delivered
/// while the host's main run loop runs). `FrameSettler`s made with `makeSettler()` capture through
/// this instance, so they apply the same exclusions. An excluded app in front does not stop capturing:
/// that policy belongs to the session.
///
/// Checks `CGPreflightScreenCaptureAccess` first and throws `PlatformError.permissionMissing` instead of
/// letting ScreenCaptureKit show a prompt. `pointsPerPixel` converts image pixels to screen points;
/// the main display's origin is the global origin, so `x * pointsPerPixel` is already a global point.
public final class ScreenCapturer: ScreenCapturing, RegionCapturing, @unchecked Sendable {
    public static let defaultJPEGQuality = 0.7
    /// `captureRegion`'s long-edge limit when none is given: the planner's screenshot long edge.
    public static let defaultRegionLongEdge = 1280

    public let jpegQuality: Double
    public let excludesOwnWindows: Bool

    private let lock = NSLock()
    private var excluded: Set<String>
    private var cache = ExclusionFilterCache<SCContentFilter>()
    private var launchObserver: NSObjectProtocol?

    /// `excludedBundleIDs`: apps whose windows must never be captured (normalized: trimmed, lowercased).
    public init(
        jpegQuality: Double = ScreenCapturer.defaultJPEGQuality,
        excludesOwnWindows: Bool = true,
        excludedBundleIDs: Set<String> = []
    ) {
        self.jpegQuality = jpegQuality
        self.excludesOwnWindows = excludesOwnWindows
        self.excluded = CaptureExclusion.normalize(excludedBundleIDs)
        launchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: nil
        ) { [weak self] _ in
            self?.invalidateFilter()
        }
    }

    deinit {
        if let launchObserver { NSWorkspace.shared.notificationCenter.removeObserver(launchObserver) }
    }

    /// The bundle IDs currently excluded, normalized.
    public var excludedBundleIDs: Set<String> {
        lock.withLock { excluded }
    }

    /// Replaces the excluded bundle IDs (for example when settings change). The next capture builds a
    /// new filter.
    public func setExcludedBundleIDs(_ bundleIDs: Set<String>) {
        let normalized = CaptureExclusion.normalize(bundleIDs)
        lock.withLock {
            guard normalized != excluded else { return }
            excluded = normalized
            cache.invalidate()
        }
    }

    /// A `FrameSettler` that captures through this capturer, with the same exclusions.
    public func makeSettler() -> FrameSettler {
        FrameSettler(capturer: self)
    }

    private func invalidateFilter() {
        lock.withLock { cache.invalidate() }
    }

    public func captureFrame(maxLongEdge: Int) async throws -> CapturedFrame {
        let (displayID, bounds, scale) = try mainDisplay()
        let size = CaptureGeometry.outputSize(pointSize: bounds.size, backingScale: scale, maxLongEdge: maxLongEdge)
        return try await limitedScreenshot(display: displayID, sourceRect: nil, pointWidth: Double(bounds.width), size: size)
    }

    /// A rectangle of the main display at its native resolution (points × backing scale), for zooming
    /// in: `region` in global screen points, as `click x y` and the planner's coordinates, clipped to
    /// the main display; long edge ≤ `maxLongEdge` (pass the planner's screenshot long edge: the zoom
    /// then fits the usual screenshot size, scaled down only when the region is that large). Same rules
    /// as `captureFrame`: the permission is checked, never prompted for; OnlySky's own windows and the
    /// excluded apps' windows are left out (the same cached filter); cursor hidden; JPEG in memory,
    /// never written to disk. Secure input, like an excluded app in front, is the session's policy, as
    /// for frames: check it before calling. `pointsPerPixel` is the region's points per image pixel.
    /// Nil when nothing of the region (at least 1×1 point) lies on the main display.
    public func captureRegion(_ region: CGRect, maxLongEdge: Int = ScreenCapturer.defaultRegionLongEdge) async throws -> CapturedFrame? {
        let (displayID, bounds, scale) = try mainDisplay()
        guard let source = CaptureGeometry.regionSource(region, display: bounds) else { return nil }
        let size = CaptureGeometry.outputSize(pointSize: source.size, backingScale: scale, maxLongEdge: maxLongEdge)
        return try await limitedScreenshot(display: displayID, sourceRect: source, pointWidth: Double(source.width), size: size)
    }

    /// The main display, its bounds (global points) and its backing scale; throws without the Screen
    /// Recording permission (checked, never prompted for) or a usable display.
    private func mainDisplay() throws -> (CGDirectDisplayID, CGRect, Double) {
        guard CGPreflightScreenCaptureAccess() else { throw PlatformError.permissionMissing(.screenRecording) }
        let displayID = CGMainDisplayID()
        let bounds = CGDisplayBounds(displayID)
        guard bounds.width > 0, bounds.height > 0 else { throw PlatformError.noDisplay }
        let nativeWidth = CGDisplayCopyDisplayMode(displayID)?.pixelWidth ?? Int(bounds.width)
        return (displayID, bounds, Double(nativeWidth) / Double(bounds.width))
    }

    /// `screenshot`, but ScreenCaptureKit is not waited for without end (`TimeLimit.captureMs`), nor by a cancelled caller.
    private func limitedScreenshot(display: CGDirectDisplayID, sourceRect: CGRect?, pointWidth: Double, size: (width: Int, height: Int)) async throws -> CapturedFrame {
        let result = await TimeLimit.within(milliseconds: TimeLimit.captureMs) { () -> Result<CapturedFrame, any Error> in
            do {
                return .success(try await self.screenshot(display: display, sourceRect: sourceRect, pointWidth: pointWidth, size: size))
            } catch {
                return .failure(error)
            }
        }
        guard let result else {
            throw PlatformError.captureFailed(
                Task.isCancelled ? tr("interrotta", "interrupted") : tr("lo schermo non risponde", "the display isn’t responding"))
        }
        return try result.get()
    }

    /// One screenshot through the exclusion filter, encoded as JPEG in memory. `sourceRect`: display
    /// points relative to the display's origin (nil = the whole display); `pointWidth`: its width in points.
    private func screenshot(display displayID: CGDirectDisplayID, sourceRect: CGRect?, pointWidth: Double, size: (width: Int, height: Int)) async throws -> CapturedFrame {
        let configuration = SCScreenshotConfiguration()
        configuration.width = size.width
        configuration.height = size.height
        if let sourceRect { configuration.sourceRect = sourceRect }
        configuration.showsCursor = false
        configuration.dynamicRange = .sdr
        configuration.fileURL = nil

        let output: SCScreenshotOutput
        do {
            output = try await SCScreenshotManager.captureScreenshot(contentFilter: try await filter(for: displayID), configuration: configuration)
        } catch let error as PlatformError {
            throw error
        } catch {
            throw PlatformError.captureFailed(error.localizedDescription)
        }
        guard let image = output.sdrImage else { throw PlatformError.captureFailed(tr("nessuna immagine", "no image")) }
        guard let jpeg = JPEGEncoder.encode(image, quality: jpegQuality) else {
            throw PlatformError.captureFailed(tr("codifica JPEG non riuscita", "JPEG encoding failed"))
        }
        return CapturedFrame(
            jpeg: jpeg,
            pixelWidth: image.width,
            pixelHeight: image.height,
            pointsPerPixel: CaptureGeometry.pointsPerPixel(pointWidth: pointWidth, pixelWidth: image.width),
            takenAt: Date()
        )
    }

    /// The display filter without OnlySky's and the excluded apps' windows. Cached (see
    /// `ExclusionFilterCache`): enumerating windows takes tens of ms, too slow to repeat on every
    /// settler poll.
    private func filter(for displayID: CGDirectDisplayID) async throws -> SCContentFilter {
        let now = ProcessInfo.processInfo.systemUptime
        let (exclusions, cached, generation) = lock.withLock {
            (excluded, cache.filter(display: displayID, exclusions: excluded, now: now), cache.generation)
        }
        if let cached { return cached }

        let content: SCShareableContent
        do {
            // Off-screen windows too: an excluded app is listed (and so excludable) even while its
            // windows are hidden, minimized or on another Space, and stays excluded when they appear.
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        } catch {
            throw PlatformError.captureFailed(error.localizedDescription)
        }
        // Never another display: bounds and scale are this one's, and every click would land elsewhere.
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw PlatformError.noDisplay
        }
        let apps = content.applications.map { ShareableApp(bundleID: $0.bundleIdentifier, pid: $0.processID) }
        let pids = CaptureExclusion.excludedPIDs(
            apps,
            excluding: exclusions,
            ownPID: excludesOwnWindows ? ProcessInfo.processInfo.processIdentifier : nil
        )
        let filter = SCContentFilter(
            display: display,
            excludingApplications: content.applications.filter { pids.contains($0.processID) },
            exceptingWindows: []
        )
        lock.withLock {
            _ = cache.store(filter, display: displayID, exclusions: exclusions, now: ProcessInfo.processInfo.systemUptime, resolvedAt: generation)
        }
        return filter
    }
}

/// Captures a rectangle of the screen at native resolution (`ScreenCapturer.captureRegion`), for a host's
/// zoom (`PlannerHost.captureZoom(region:)`): a capturer typed as `ScreenCapturing` offers it when it
/// also conforms to this.
public protocol RegionCapturing: Sendable {
    /// `region` in global screen points; nil when nothing of it lies on the captured display.
    func captureRegion(_ region: CGRect, maxLongEdge: Int) async throws -> CapturedFrame?
}
