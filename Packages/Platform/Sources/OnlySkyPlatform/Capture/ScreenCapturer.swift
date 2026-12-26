import AppKit
import CoreGraphics
import Foundation
import OnlySkyContract
import ScreenCaptureKit

/// `ScreenCapturing` with ScreenCaptureKit: the display of the window in front (`displayInUse`), JPEG quality 0.7,
/// long edge ≤ `maxLongEdge` pixels, cursor hidden. Left out of every capture: OnlySky's own
/// windows (HUD, ring), and the windows of every running app whose bundle ID is in
/// `excludedBundleIDs` — case-insensitive, helper processes included (see `CaptureExclusion`).
///
/// The application list is resolved again at least every 2 s for each display, whenever the excluded set
/// changes, and as soon as an application is launched (NSWorkspace notification, delivered
/// while the host's main run loop runs). An action about to be performed has it resolved ahead (`prepareToCapture`). `FrameSettler`s made with `makeSettler()` capture through
/// this instance, so they apply the same exclusions. An excluded app in front does not stop capturing:
/// that policy belongs to the session.
///
/// Checks `CGPreflightScreenCaptureAccess` first and throws `PlatformError.permissionMissing` instead of
/// letting ScreenCaptureKit show a prompt. A pixel of the frame is the global point `origin + pixel * pointsPerPixel`.
public final class ScreenCapturer: ScreenCapturing, RegionCapturing, DisplayCapturing, CapturePreparing, @unchecked Sendable {
    public static let defaultJPEGQuality = 0.7
    /// `captureRegion`'s long-edge limit when none is given: the planner's screenshot long edge.
    public static let defaultRegionLongEdge = 1280

    public let jpegQuality: Double
    public let excludesOwnWindows: Bool
    /// They say which display to capture when there are several.
    private let frontWindow: any FrontWindowLocating
    private let pointer: @Sendable () -> CGPoint?

    private let filters: ExclusionFilterSource<SCContentFilter>
    private var launchObserver: NSObjectProtocol?

    /// `excludedBundleIDs`: apps whose windows must never be captured (normalized: trimmed, lowercased).
    public init(
        jpegQuality: Double = ScreenCapturer.defaultJPEGQuality,
        excludesOwnWindows: Bool = true,
        excludedBundleIDs: Set<String> = [],
        frontWindow: any FrontWindowLocating = SystemFrontWindow(),
        pointer: @escaping @Sendable () -> CGPoint? = { CGEvent(source: nil)?.location }
    ) {
        self.jpegQuality = jpegQuality
        self.frontWindow = frontWindow
        self.pointer = pointer
        self.excludesOwnWindows = excludesOwnWindows
        filters = ExclusionFilterSource(excluded: CaptureExclusion.normalize(excludedBundleIDs)) { display, excluded in
            try await Self.filter(for: display, excluding: excluded, ownWindows: excludesOwnWindows)
        }
        launchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: nil
        ) { [weak self] _ in
            self?.filters.invalidate()
        }
    }

    deinit {
        if let launchObserver { NSWorkspace.shared.notificationCenter.removeObserver(launchObserver) }
    }

    /// The bundle IDs currently excluded, normalized.
    public var excludedBundleIDs: Set<String> { filters.excluded }

    /// Replaces the excluded bundle IDs (for example when settings change). The next capture builds a
    /// new filter.
    public func setExcludedBundleIDs(_ bundleIDs: Set<String>) {
        filters.setExcluded(CaptureExclusion.normalize(bundleIDs))
    }

    /// A `FrameSettler` that captures through this capturer, with the same exclusions.
    public func makeSettler() -> FrameSettler {
        FrameSettler(capturer: self)
    }

    public func prepareToCapture() {
        Task {
            guard let displays = try? connected(), let index = await displayInUse(of: displays) else { return }
            filters.prepare(displays[index].id)
        }
    }

    public func captureFrame(maxLongEdge: Int) async throws -> CapturedFrame {
        let displays = try connected()
        guard let index = await displayInUse(of: displays) else { throw PlatformError.noDisplay }
        return try await limitedScreenshot(.whole(index, of: displays, maxLongEdge: maxLongEdge))
    }

    /// The display to look at now: the front window's, wherever it has moved to (`DisplayLayout.index(window:pointer:)`).
    /// With only one nothing is asked.
    func displayInUse(of displays: [ConnectedDisplay]) async -> Int? {
        guard displays.count > 1 else { return displays.isEmpty ? nil : 0 }
        return DisplayLayout(displays.map(\.bounds)).index(window: await frontWindow.frontWindow()?.frame, pointer: pointer())
    }

    public func captureDisplay(named name: String, maxLongEdge: Int) async throws -> CapturedFrame? {
        let displays = try connected()
        guard let index = DisplayLayout(displays.map(\.bounds)).index(named: name) else { return nil }
        return try await limitedScreenshot(.whole(index, of: displays, maxLongEdge: maxLongEdge))
    }

    /// A rectangle of a display at its native resolution (points × backing scale), for zooming
    /// in: `region` in global screen points, as `click x y` and the planner's coordinates, clipped to
    /// the display that holds most of it; long edge ≤ `maxLongEdge` (pass the planner's screenshot long edge: the zoom
    /// then fits the usual screenshot size, scaled down only when the region is that large). Same rules
    /// as `captureFrame`: the permission is checked, never prompted for; OnlySky's own windows and the
    /// excluded apps' windows are left out (the same cached filter); cursor hidden; JPEG in memory,
    /// never written to disk. Secure input, like an excluded app in front, is the session's policy, as
    /// for frames: check it before calling. `pointsPerPixel` is the region's points per image pixel.
    /// Nil when nothing of the region (at least 1×1 point) lies on a display.
    public func captureRegion(_ region: CGRect, maxLongEdge: Int = ScreenCapturer.defaultRegionLongEdge) async throws -> CapturedFrame? {
        guard let target = CaptureTarget.region(region, of: try connected(), maxLongEdge: maxLongEdge) else { return nil }
        return try await limitedScreenshot(target)
    }

    /// The displays there are; throws without the Screen Recording permission (checked, never prompted for).
    private func connected() throws -> [ConnectedDisplay] {
        guard CGPreflightScreenCaptureAccess() else { throw PlatformError.permissionMissing(.screenRecording) }
        return ConnectedDisplays.current()
    }

    /// `screenshot`, but ScreenCaptureKit is not waited for without end (`TimeLimit.captureMs`), nor by a cancelled caller.
    private func limitedScreenshot(_ target: CaptureTarget) async throws -> CapturedFrame {
        let result = await TimeLimit.within(milliseconds: TimeLimit.captureMs) { () -> Result<CapturedFrame, any Error> in
            do {
                return .success(try await self.screenshot(target))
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

    /// One screenshot through the exclusion filter, encoded as JPEG in memory.
    private func screenshot(_ target: CaptureTarget) async throws -> CapturedFrame {
        let configuration = SCScreenshotConfiguration()
        configuration.width = target.pixelWidth
        configuration.height = target.pixelHeight
        if let source = target.source { configuration.sourceRect = source }
        configuration.showsCursor = false
        configuration.dynamicRange = .sdr
        configuration.fileURL = nil

        let output: SCScreenshotOutput
        do {
            output = try await SCScreenshotManager.captureScreenshot(contentFilter: try await filters.filter(for: target.display.id), configuration: configuration)
        } catch let error as PlatformError {
            throw error
        } catch {
            throw PlatformError.captureFailed(error.localizedDescription)
        }
        guard let image = output.sdrImage else { throw PlatformError.captureFailed(tr("nessuna immagine", "no image")) }
        guard let jpeg = JPEGEncoder.encode(image, quality: jpegQuality) else {
            throw PlatformError.captureFailed(tr("codifica JPEG non riuscita", "JPEG encoding failed"))
        }
        return target.frame(jpeg: jpeg, pixelWidth: image.width, pixelHeight: image.height, takenAt: Date())
    }

    /// The display filter without OnlySky's and the excluded apps' windows. Kept (`ExclusionFilterSource`): enumerating windows
    /// takes tens of ms, too slow to repeat on every settler poll.
    private static func filter(for displayID: CGDirectDisplayID, excluding excluded: Set<String>, ownWindows: Bool) async throws -> SCContentFilter {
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
            excluding: excluded,
            ownPID: ownWindows ? ProcessInfo.processInfo.processIdentifier : nil
        )
        return SCContentFilter(
            display: display,
            excludingApplications: content.applications.filter { pids.contains($0.processID) },
            exceptingWindows: []
        )
    }
}

/// Makes ready what a capture needs (`ScreenCapturer.prepareToCapture`), for one that is about to come.
public protocol CapturePreparing: Sendable {
    /// Returns at once; captures nothing.
    func prepareToCapture()
}

/// Captures a rectangle of the screen at native resolution (`ScreenCapturer.captureRegion`), for a host's
/// zoom (`PlannerHost.captureZoom(region:)`): a capturer typed as `ScreenCapturing` offers it when it
/// also conforms to this.
public protocol RegionCapturing: Sendable {
    /// `region` in global screen points; nil when nothing of it lies on a display.
    func captureRegion(_ region: CGRect, maxLongEdge: Int) async throws -> CapturedFrame?
}

/// Captures a display chosen by its name (`DisplayLayout.names`), whatever window is in front.
public protocol DisplayCapturing: Sendable {
    /// Nil when no display has that name.
    func captureDisplay(named name: String, maxLongEdge: Int) async throws -> CapturedFrame?
}
