// OnlySkyCore — what a standing alert waits for («quando finisce il download avvisami»): a check that the Mac can do alone.
import Foundation

/// The app a check looks at, as the owner knows it and as the Mac does.
public struct AlertApp: Equatable, Sendable {
    public let name: String
    public let bundleID: String

    public init(name: String, bundleID: String) {
        self.name = name
        self.bundleID = bundleID
    }
}

/// A sound that can be waited for: those the Mac tells apart by itself.
public enum AwaitedSound: String, CaseIterable, Sendable, Codable {
    case clap, knock, doorbell, phone, alarm, beep, dog, cat, whistle
    case fingerSnap = "finger_snap"
    case babyCrying = "baby_crying"
    case glassBreaking = "glass_breaking"
    case carHorn = "car_horn"
}

public enum AlertCheck: Equatable, Sendable {
    case textAppears(String, app: AlertApp)
    case textDisappears(String, app: AlertApp)
    case appOpens(AlertApp)
    case appQuits(AlertApp)
    /// In the Downloads folder; `named`: part of the file's name, nil for whichever ends first.
    case downloadFinishes(named: String?)
    case time(Date)
    case sound(AwaitedSound)
    /// Something only an eye can tell: a model is asked, at a slow pace.
    case screen(String, app: AlertApp?)

    /// For the journal: the kind alone, never what is waited for.
    public var kind: String {
        switch self {
        case .textAppears: "text_appears"
        case .textDisappears: "text_disappears"
        case .appOpens: "app_opens"
        case .appQuits: "app_quits"
        case .downloadFinishes: "download_finishes"
        case .time: "time"
        case .sound: "sound"
        case .screen: "screen"
        }
    }

    /// The app this check reads, or nil when it reads none.
    public var app: AlertApp? {
        switch self {
        case .textAppears(_, let app), .textDisappears(_, let app), .appOpens(let app), .appQuits(let app): app
        case .screen(_, let app): app
        case .downloadFinishes, .time, .sound: nil
        }
    }
}
