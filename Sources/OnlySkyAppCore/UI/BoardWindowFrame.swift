// OnlySkyAppCore — where the board's window opens, in AppKit's screen points: where the owner left it, if that can
// still be seen; else at the top right of the screen the pointer is on.
import CoreGraphics
import Foundation

public enum BoardWindowFrame {
    static let key = "board.frame"
    static let first = CGSize(width: 760, height: 520)
    /// The foot's buttons and a few words fit.
    public static let least = CGSize(width: 520, height: 300)
    static let margin: CGFloat = 20
    /// So much of it must be on a screen: enough to be seen and dragged.
    static let seen = CGSize(width: 160, height: 100)

    public static func load(from store: PreferenceStoring) -> CGRect? {
        guard let numbers = store.object(forKey: key) as? [Double], numbers.count == 4 else { return nil }
        let frame = CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
        return OverlayGeometry.isUsable(frame) ? frame : nil
    }

    public static func save(_ frame: CGRect, in store: PreferenceStoring) {
        guard OverlayGeometry.isUsable(frame) else { return }
        store.set([frame.minX, frame.minY, frame.width, frame.height].map(Double.init), forKey: key)
    }

    /// `screens`: what can be used of each (`NSScreen.visibleFrame`); `pointer`: the one the pointer is on.
    public static func opening(saved: CGRect?, screens: [CGRect], pointer: CGRect) -> CGRect {
        if var saved {
            saved.size = CGSize(width: max(least.width, saved.width), height: max(least.height, saved.height))
            let isSeen = screens.contains { screen in
                let part = screen.intersection(saved)
                return !part.isNull && part.width >= seen.width && part.height >= seen.height
            }
            if isSeen { return saved }
        }
        let size = CGSize(width: min(first.width, pointer.width - 2 * margin), height: min(first.height, pointer.height - 2 * margin))
        return CGRect(x: pointer.maxX - margin - size.width, y: pointer.maxY - margin - size.height, width: size.width, height: size.height)
    }
}
