// Spend in tests: an executor that charges the turn's meter, and monthly ledgers in a temporary folder with
// a fixed calendar and the harness clock. Nothing here touches the real Application Support folder.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels
@testable import OnlySkyKit

/// An executor that records `usd` of spend into `meter` on every request, then yields `lines`.
final class SpendingExecutor: ActionLineStreaming, @unchecked Sendable {
    private let meter: CostMeter
    private let usd: Double
    private let lines: [String]
    private let count = Locked(0)

    init(meter: CostMeter, usd: Double, lines: [String] = ["done"]) {
        self.meter = meter
        self.usd = usd
        self.lines = lines
    }

    var requests: Int { count.current }

    func lines(for turn: ExecutorTurn) -> AsyncThrowingStream<String, Error> {
        count.withLock { $0 += 1 }
        meter.record(sonnetSpend(usd: usd))
        let lines = self.lines
        return AsyncThrowingStream { continuation in
            for line in lines { continuation.yield(line + "\n") }
            continuation.finish()
        }
    }
}

/// Gregorian, UTC: month boundaries do not depend on the machine's time zone.
let utcCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

func utcDate(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
    utcCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

/// A fresh `…/OnlySkyKitTests-usage-<uuid>/usage` path (not created).
func makeUsageDirectory() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("OnlySkyKitTests-usage-\(UUID().uuidString)", isDirectory: true)
        .appendingPathComponent("usage", isDirectory: true)
}

func removeUsageDirectory(_ directory: URL) {
    try? FileManager.default.removeItem(at: directory.deletingLastPathComponent())
}

func testLedger(_ directory: URL, clock: Locked<Date>) -> MonthlyLedger {
    MonthlyLedger(directory: directory, now: { clock.current }, calendar: utcCalendar)
}

/// $ amounts compared to the cent's hundredth.
func same(_ left: Double?, _ right: Double) -> Bool {
    guard let left else { return false }
    return abs(left - right) < 0.0001
}
