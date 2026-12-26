// How charged the Mac is, as its menu bar says it. Read once, when it is asked for: nothing is watched and no permission is needed.
import Foundation
import IOKit.ps

public struct MacBattery: Equatable, Sendable {
    /// 0...100; nil: this Mac has no battery.
    public let percent: Int?
    public let isPluggedIn: Bool
    /// False on the mains too, when it is full or macOS holds it back.
    public let isCharging: Bool

    public init(percent: Int?, isPluggedIn: Bool, isCharging: Bool) {
        (self.percent, self.isPluggedIn, self.isCharging) = (percent, isPluggedIn, isCharging)
    }

    /// Nil: macOS did not say.
    public static func read() -> MacBattery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        return MacBattery(sources: list.compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] })
    }

    /// `sources`: what macOS lists, the battery of an external supply too.
    init?(sources: [[String: Any]]) {
        guard let own = sources.first(where: { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType && $0[kIOPSIsPresentKey] as? Bool != false }) else {
            self.init(percent: nil, isPluggedIn: true, isCharging: false)
            return
        }
        guard let charge = own[kIOPSCurrentCapacityKey] as? Int, let most = own[kIOPSMaxCapacityKey] as? Int, most > 0 else { return nil }
        self.init(
            percent: min(100, max(0, Int((Double(charge) / Double(most) * 100).rounded()))),
            isPluggedIn: own[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue, isCharging: own[kIOPSIsChargingKey] as? Bool == true
        )
    }
}
