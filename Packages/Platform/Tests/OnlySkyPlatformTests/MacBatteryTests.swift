import IOKit.ps
import Testing
@testable import OnlySkyPlatform

@Suite("How charged the Mac is")
struct MacBatteryTests {
    private func source(_ charge: Int, of most: Int = 100, charging: Bool, state: String, type: String = kIOPSInternalBatteryType) -> [String: Any] {
        [kIOPSTypeKey: type, kIOPSIsPresentKey: true, kIOPSCurrentCapacityKey: charge, kIOPSMaxCapacityKey: most, kIOPSIsChargingKey: charging, kIOPSPowerSourceStateKey: state]
    }

    @Test("Its own battery, not that of an external supply")
    func own() {
        #expect(MacBattery(sources: [source(62, charging: true, state: kIOPSACPowerValue)]) == MacBattery(percent: 62, isPluggedIn: true, isCharging: true))
        #expect(MacBattery(sources: [source(3_100, of: 5_000, charging: false, state: kIOPSBatteryPowerValue)]) == MacBattery(percent: 62, isPluggedIn: false, isCharging: false))
        let supply = source(90, charging: false, state: kIOPSACPowerValue, type: kIOPSUPSType)
        #expect(MacBattery(sources: [supply]) == MacBattery(percent: nil, isPluggedIn: true, isCharging: false))
        #expect(MacBattery(sources: [supply, source(20, charging: false, state: kIOPSBatteryPowerValue)])?.percent == 20)
        #expect(MacBattery(sources: [])?.percent == nil)
        #expect(MacBattery(sources: [[kIOPSTypeKey: kIOPSInternalBatteryType]]) == nil)
    }
}
