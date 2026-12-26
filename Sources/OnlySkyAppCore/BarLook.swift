// OnlySkyAppCore — how the owner wants the bar: where it writes and how big. Asked for in words (`BarPhrases`) or in the settings; both are
// remembered. With nothing asked it goes by itself where it hides least (`BarPlacement`).
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore

public enum BarTextSize: String, CaseIterable, Identifiable, Sendable {
    case small, standard, large, largest, huge

    public var id: String { rawValue }

    public var scale: CGFloat {
        switch self {
        case .small: 0.88
        case .standard: 1
        case .large: 1.25
        case .largest: 1.5
        case .huge: 2
        }
    }

    public var title: String {
        switch self {
        case .small: tr("Piccolo", "Small")
        case .standard: tr("Normale", "Normal")
        case .large: tr("Grande", "Large")
        case .largest: tr("Molto grande", "Extra large")
        case .huge: tr("Enorme", "Huge")
        }
    }
}

extension BarSlot {
    public init(row: BarCommand.Row, side: BarCommand.Side) {
        self = switch (row, side) {
        case (.top, .left): .topLeading
        case (.top, .centre): .topCentre
        case (.top, .right): .topTrailing
        case (.bottom, .left): .bottomLeading
        case (.bottom, .centre): .bottomCentre
        case (.bottom, .right): .bottomTrailing
        }
    }

    public var row: BarCommand.Row {
        switch self {
        case .topLeading, .topCentre, .topTrailing: .top
        case .bottomLeading, .bottomCentre, .bottomTrailing: .bottom
        }
    }

    public var side: BarCommand.Side {
        switch self {
        case .topLeading, .bottomLeading: .left
        case .topCentre, .bottomCentre: .centre
        case .topTrailing, .bottomTrailing: .right
        }
    }

    static let inReadingOrder: [BarSlot] = [.topLeading, .topCentre, .topTrailing, .bottomLeading, .bottomCentre, .bottomTrailing]

    /// «In alto a destra» / “Top right”: in the settings.
    public var title: String { DisplayText.capitalized(corner) }

    /// «in alto a destra» / “at the top right”: in a sentence.
    public var words: String { tr(corner, "at the \(corner)") }

    private var corner: String {
        let side = switch side {
        case .left: tr("a sinistra", "left")
        case .centre: tr("al centro", "center")
        case .right: tr("a destra", "right")
        }
        return (row == .top ? tr("in alto ", "top ") : tr("in basso ", "bottom ")) + side
    }
}

public struct BarLook: Equatable, Sendable {
    /// The place chosen; nil: where it hides least.
    public var place: BarSlot?
    /// «Spostati»: not there, until something else is asked. Never remembered at the next launch.
    public var avoided: BarSlot?
    public var size: BarTextSize

    public init(place: BarSlot? = nil, avoided: BarSlot? = nil, size: BarTextSize = .standard) {
        self.place = place
        self.avoided = avoided
        self.size = size
    }

    /// The look after `commands`, and the line that says so. `current`: where the bar is now.
    public func applying(_ commands: [BarCommand], current: BarSlot?) -> (look: BarLook, said: String) {
        var look = self
        var said: [String] = []
        for command in commands {
            switch command {
            case .move(let row, let side):
                let from = place ?? current ?? .bottomCentre
                let to = BarSlot(row: row ?? from.row, side: side ?? from.side)
                (look.place, look.avoided) = (to, nil)
                said.append(tr("Da ora scrivo \(to.words).", "From now on I’ll write \(to.words)."))
            case .stay:
                let here = current ?? place ?? .bottomCentre
                (look.place, look.avoided) = (here, nil)
                said.append(tr("Resto \(here.words).", "I’ll stay \(here.words)."))
            case .aside:
                look.avoided = current ?? place ?? .bottomCentre
                said.append(tr("Mi sposto. Con «torna al tuo posto» ritorno.", "I’ll move aside. Say “go back to your place” and I’ll come back."))
            case .back where place != nil && avoided != nil:
                look.avoided = nil
                said.append(tr("Torno \(place?.words ?? "").", "I’m back \(place?.words ?? "")."))
            case .automatic, .back:
                (look.place, look.avoided) = (nil, nil)
                said.append(tr("Da ora mi metto dove copro meno.", "From now on I’ll go where I cover least."))
            case .bigger, .smaller:
                let sizes = BarTextSize.allCases
                let index = sizes.firstIndex(of: look.size)! + (command == .bigger ? 1 : -1)
                if sizes.indices.contains(index) {
                    look.size = sizes[index]
                    said.append(tr("Testo: \(look.size.title.lowercased()).", "Text: \(look.size.title.lowercased())."))
                } else {
                    said.append(
                        command == .bigger
                            ? tr("È già la grandezza massima.", "It’s already as big as it gets.")
                            : tr("È già la grandezza minima.", "It’s already as small as it gets.")
                    )
                }
            case .standardSize:
                look.size = .standard
                said.append(tr("Testo: normale.", "Text: normal."))
            }
        }
        return (look, said.joined(separator: " "))
    }
}
