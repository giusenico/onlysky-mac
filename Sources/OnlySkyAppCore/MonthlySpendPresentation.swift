// OnlySkyAppCore — the month's spend at the foot of the panel under the icon: this month's API spend against the monthly cap
// (Kit's `Session.monthlySpend`), in dollars, with a thin bar that turns amber from 80%
// and red at 100%. Every state also has its own words, so it never depends on colour alone.
import Combine
import Foundation
import OnlySkyContract
import OnlySkyKit

public struct SpendPresentation: Equatable, Sendable {
    public enum Level: Equatable, Sendable {
        case normal
        /// From `warningFraction` of the cap: amber.
        case warning
        /// The cap is reached (model routes are refused): red.
        case reached
        /// The month's ledger cannot be read or written (model routes are refused).
        case unreadable
    }

    public static var sectionTitle: String { tr("Spesa", "Spending") }
    public static let warningFraction = MonthlySpend.warningFraction
    public static var warningText: String { tr("Oltre l'80% del tetto mensile", "Over 80% of your monthly limit") }
    public static var reachedText: String {
        tr("Limite mensile raggiunto: restano i comandi che il Mac fa da solo", "Monthly limit reached: only what the Mac can do by itself still works")
    }
    public static var unreadableTitle: String { tr("Registro della spesa illeggibile", "The spending record can’t be read") }
    /// Kit keeps the ledger here (`MonthlyLedger.defaultDirectory`); Kit's message names the exact file.
    public static let ledgerFolder = "~/Library/Application Support/OnlySky/usage/"

    public let title: String
    /// The same without «Questo mese», for the panel's foot.
    public let short: String
    /// The line under the bar; nil below the warning threshold.
    public let detail: String?
    /// How full the bar is, 0…1.
    public let fraction: Double
    public let level: Level
    /// Kit's full message when the ledger is unreadable (it names the file).
    public let toolTip: String?

    public init(_ spend: MonthlySpend) {
        if let unreadable = spend.unreadable {
            title = Self.unreadableTitle
            short = title
            detail = Self.ledgerFolder
            fraction = 0
            level = .unreadable
            toolTip = unreadable
            return
        }
        let spent = Self.finiteNonNegative(spend.spentUSD)
        let cap = Self.finiteNonNegative(spend.capUSD)
        title = tr("Questo mese: \(Self.dollars(spent)) di \(Self.capText(cap))", "This month: \(Self.dollars(spent)) of \(Self.capText(cap))")
        short = tr("\(Self.dollars(spent)) di \(Self.capText(cap)) al mese", "\(Self.dollars(spent)) of \(Self.capText(cap)) a month")
        fraction = cap > 0 ? min(1, spent / cap) : 1
        toolTip = nil
        if spend.capReached {
            level = .reached
            detail = Self.reachedText
        } else if spent >= cap * Self.warningFraction {
            level = .warning
            detail = Self.warningText
        } else {
            level = .normal
            detail = nil
        }
    }

    /// What VoiceOver reads for the row.
    public var accessibilityText: String {
        ([Self.sectionTitle, title] + (detail.map { [$0] } ?? [])).joined(separator: ". ")
    }

    /// «$1.234,50» / “$1,234.50”: two decimals, written as the interface's language does (whatever the system's locale).
    public static func dollars(_ usd: Double) -> String {
        let cents = Int((finiteNonNegative(usd) * 100).rounded())
        return "$\(DisplayText.grouped(cents / 100))\(tr(",", "."))\(String(format: "%02d", cents % 100))"
    }

    /// The cap: «$100» when whole, «$12,50» / “$12.50” otherwise.
    public static func capText(_ usd: Double) -> String {
        let cents = Int((finiteNonNegative(usd) * 100).rounded())
        return cents % 100 == 0 ? "$\(DisplayText.grouped(cents / 100))" : dollars(usd)
    }

    private static func finiteNonNegative(_ value: Double) -> Double {
        value.isFinite ? max(0, value) : 0
    }
}

/// The figure the menu shows, refreshed by `SessionCoordinator` (session built, turn finished, menu opened).
@MainActor
public final class SpendStatus: ObservableObject {
    @Published public private(set) var spend: MonthlySpend?

    public init() {}

    public var presentation: SpendPresentation? { spend.map(SpendPresentation.init) }

    public func update(_ newSpend: MonthlySpend?) {
        if newSpend != spend { spend = newSpend }
    }
}
