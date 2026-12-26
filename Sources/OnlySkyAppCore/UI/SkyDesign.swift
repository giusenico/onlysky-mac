// OnlySkyAppCore — the look of OnlySky in one place: colours (light, dark, Increase Contrast), type, spacing, corner
// radii and movement. Every view takes its numbers from here; a view never invents its own.
//
// The idea: OnlySky is a small round window on the sky (`SkyOrb`). What it is doing is the hour in that window —
// day at rest and when it speaks, the blue hour while it thinks, sunset when it waits for the owner — and everything
// around it is only quiet type on a light slab (`skySurface`).
//
// Text colours are chosen for the worst case: at least 4.5:1 on the slab over pure white and pure black, even if
// the material behind it blurred nothing (`SkyDesignTests`).
import AppKit
import SwiftUI

// MARK: - Colours

public enum SkyColor {
    /// An sRGB colour from 0xRRGGBB.
    static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1
        )
    }

    /// One colour in each look, 0xRRGGBB; Increase Contrast falls back to the ordinary look.
    struct Shades {
        let light, dark: UInt32
        var lightContrast: UInt32?
        var darkContrast: UInt32?

        func hex(isDark: Bool, highContrast: Bool) -> UInt32 {
            isDark ? (highContrast ? darkContrast ?? dark : dark) : (highContrast ? lightContrast ?? light : light)
        }

        /// The colour that follows the appearance.
        var color: NSColor {
            NSColor(name: nil) { appearance in
                let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
                let isDark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
                let highContrast = match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua
                return rgb(hex(isDark: isDark, highContrast: highContrast))
            }
        }
    }

    // Text.
    static let textShades = Shades(light: 0x0F1A2A, dark: 0xF4F7FC, lightContrast: 0x000000, darkContrast: 0xFFFFFF)
    static let secondaryShades = Shades(light: 0x485366, dark: 0xAEB8C8, lightContrast: 0x2A3342, darkContrast: 0xD5DCE8)
    static let accentShades = Shades(light: 0x154FA6, dark: 0x9CC9FF, lightContrast: 0x0B3A82, darkContrast: 0xC4DEFF)
    static let warningShades = Shades(light: 0x874000, dark: 0xFFB454, lightContrast: 0x6B3200, darkContrast: 0xFFC97F)
    static let errorShades = Shades(light: 0xA01D16, dark: 0xFFA79E, lightContrast: 0x7F120C, darkContrast: 0xFFBDB6)
    static let turnShades = Shades(light: 0x095C60, dark: 0x7FE0D6, lightContrast: 0x06474A, darkContrast: 0xA9F0E8)
    /// The edge of a box that can be scrolled.
    static let edgeShades = Shades(light: 0x7C889A, dark: 0x77839A, lightContrast: 0x485366, darkContrast: 0xAEB8C8)
    /// Check marks and what is granted.
    static let successShades = Shades(light: 0x1B7A3E, dark: 0x63D68B, lightContrast: 0x125C2D, darkContrast: 0x8EE8AC)

    /// Switches, radios and menus in OnlySky's windows.
    static let controlShades = Shades(light: 0x1763D6, dark: 0x5AA6F2, lightContrast: 0x0B3A82, darkContrast: 0x9CC9FF)

    static let textNS = textShades.color
    static let secondaryNS = secondaryShades.color
    static let accentNS = accentShades.color
    static let warningNS = warningShades.color
    static let errorNS = errorShades.color
    static let turnNS = turnShades.color
    static let successNS = successShades.color
    static let controlNS = controlShades.color
    static let slabNS = slabShades.color
    public static let windowNS = windowShades.color
    static let cardNS = cardShades.color
    static let raisedNS = raisedShades.color

    public static let text = Color(nsColor: textNS)
    public static let secondary = Color(nsColor: secondaryNS)
    public static let accent = Color(nsColor: accentNS)
    public static let warning = Color(nsColor: warningNS)
    public static let error = Color(nsColor: errorNS)
    public static let turn = Color(nsColor: turnNS)
    public static let success = Color(nsColor: successNS)
    public static let control = Color(nsColor: controlNS)

    // Surfaces.
    /// The floating slab: a cloud by day, the night sky by night.
    static let slabShades = Shades(light: 0xFBFDFF, dark: 0x131824)
    /// OnlySky's ordinary windows and the approval panel.
    static let windowShades = Shades(light: 0xF3F7FB, dark: 0x171C26)
    /// A raised group inside a window.
    static let cardShades = Shades(light: 0xFFFFFF, dark: 0x212836)
    /// The open one among the settings' tabs.
    static let raisedShades = Shades(light: 0xFFFFFF, dark: 0x3A4559)
    /// Where one writes, on the slab.
    static let fieldShades = Shades(light: 0xFFFFFF, dark: 0x0B0F18)
    static let field = Color(nsColor: fieldShades.color)
    static let edge = Color(nsColor: edgeShades.color)
    static let slab = Color(nsColor: slabNS)
    static let raised = Color(nsColor: raisedNS)
    public static let window = Color(nsColor: windowNS)
    public static let card = Color(nsColor: cardNS)

    // Fixed sky blues, for what is painted in the sky's colour in both looks (cursor, note, ripple).
    static let skyBrightNS = rgb(0x4FA8F5)
    static let skyDeepNS = rgb(0x1763D6)
    static let skyBright = Color(nsColor: skyBrightNS)
    static let skyDeep = Color(nsColor: skyDeepNS)
    /// Under white text: at least 4.5:1 everywhere.
    static let noteTop = Color(nsColor: rgb(0x1C6BDB))
    static let noteBottom = Color(nsColor: rgb(0x1254B8))

    /// A mark over the apps, the same in both looks: it lies on their colours, not on OnlySky's. `line` is read by its white rim and dark
    /// shade as well; `ground` is under white words (at least 4.5:1).
    struct Mark {
        let line, ground: UInt32
    }

    static let markBlue = Mark(line: 0x2A7FF0, ground: 0x1254B8)
    static let markRed = Mark(line: 0xE8352B, ground: 0xB3231B)
    static let markOrange = Mark(line: 0xF58A07, ground: 0xA34A00)
    static let markGreen = Mark(line: 0x22A559, ground: 0x17703A)
    static let markShade = Color(nsColor: rgb(0x0F1A2A))
}

/// How opaque the slab's own colour is over the blurred background.
enum SkyOpacity {
    static let slabVeil = 0.86
    /// The hour's light on the slab, strongest beside the orb.
    static let glow = 0.13
    static let hairline = 0.12
    static let hairlineContrast = 0.6
}

/// The hour in the orb: what OnlySky is doing.
enum SkyHour: CaseIterable {
    case day, morning, blueHour, noon, sunset, storm, lagoon, meadow, overcast

    init(_ mark: BarContent.Mark) {
        switch mark {
        case .resting, .reply, .question: self = .day
        case .listening: self = .morning
        case .thinking, .background: self = .blueHour
        case .acting, .dictating: self = .noon
        case .awaiting, .warning: self = .sunset
        case .error: self = .storm
        case .yourTurn, .paused: self = .lagoon
        case .done: self = .meadow
        case .ignored: self = .overcast
        }
    }

    /// Zenith, middle, horizon. White reads on the middle (3:1 or more).
    var stops: [UInt32] {
        switch self {
        case .day: return [0x1B64D8, 0x3585EA, 0x7CC1FA]
        case .morning: return [0x0B6FDB, 0x1E8AE8, 0x5FD0F5]
        case .blueHour: return [0x233C8C, 0x4A66C4, 0xE3A9B4]
        case .noon: return [0x0D47A8, 0x2370DA, 0x5AA6F2]
        case .sunset: return [0xA84405, 0xCF6A12, 0xF7B64A]
        case .storm: return [0x8E1820, 0xC43A33, 0xF08A6C]
        case .lagoon: return [0x07666C, 0x178A89, 0x67CFC0]
        case .meadow: return [0x14733B, 0x2C9153, 0x7FD39A]
        case .overcast: return [0x5C6878, 0x778394, 0xA9B4C1]
        }
    }

    var colors: [Color] { stops.map { Color(nsColor: SkyColor.rgb($0)) } }
    /// The light it throws on the slab.
    var light: Color { colors[1] }
}

// MARK: - Type (the system font)

/// The bar's own type at the size the owner chose. The orb, the pill and the spaces grow with it (`scale`), so that the state is seen from as
/// far as the words are read; with small words they stay as they are.
struct BarType {
    let reply, step, sentence, detail, stripStep, stripSentence, stripText, resting: NSFont
    let scale: CGFloat
    let maxWidth: CGFloat

    init(_ size: BarTextSize) {
        func font(_ base: NSFont, _ weight: NSFont.Weight = .regular) -> NSFont {
            size == .standard ? base : .systemFont(ofSize: (base.pointSize * size.scale * 2).rounded() / 2, weight: weight)
        }
        reply = font(SkyType.reply)
        step = font(SkyType.step, .medium)
        sentence = font(SkyType.sentence)
        detail = font(SkyType.detail)
        stripStep = font(SkyType.stripStep, .medium)
        stripSentence = font(SkyType.stripSentence)
        stripText = font(SkyType.stripText)
        scale = max(1, size.scale)
        resting = scale == 1 ? SkyType.resting : font(SkyType.resting, .medium)
        maxWidth = (BarGeometry.maxWidth * scale).rounded()
    }
}

enum SkyType {
    // The bar (`BarType` scales them).
    static let reply = NSFont.systemFont(ofSize: 17)
    static let replyLineSpacing: CGFloat = 3
    static let step = NSFont.systemFont(ofSize: 15, weight: .medium)
    static let sentence = NSFont.systemFont(ofSize: 13)
    static let detail = NSFont.systemFont(ofSize: 12)
    static let resting = NSFont.systemFont(ofSize: 13, weight: .medium)
    /// The task's strip above a reply given beside it.
    static let stripStep = NSFont.systemFont(ofSize: 13, weight: .medium)
    static let stripSentence = NSFont.systemFont(ofSize: 12)
    static let stripText = NSFont.systemFont(ofSize: 13)
    /// Guida's note.
    static let note = NSFont.systemFont(ofSize: 13, weight: .medium)

    // The field to type in, and its hint.
    static let menuField = NSFont.systemFont(ofSize: 13)
    static let menuDetail = NSFont.systemFont(ofSize: 11)

    // The panel under the icon.
    static let panelField = NSFont.systemFont(ofSize: 14)
    static let skyTitle = Font.system(size: 20, weight: .bold)
    static let skyDetail = Font.system(size: 13)
    static let panelRow = Font.system(size: 13)
    static let panelDetail = Font.system(size: 12)

    // Windows.
    static let hero = Font.system(size: 26, weight: .semibold)
    static let title = Font.system(size: 20, weight: .semibold)
    /// The control or the action being approved: two lines must hold the longest name the panel shows whole.
    static let approvalSubject = Font.system(size: 17, weight: .semibold)
    static let approvalButton = Font.system(size: 15, weight: .semibold)
    static let intro = Font.system(size: 14)
    static let heading = Font.system(size: 13, weight: .semibold)
    static let body = Font.system(size: 13)
    static let caption = Font.system(size: 11)
    static let captionStrong = Font.system(size: 11, weight: .semibold)
    static let keycap = Font.system(size: 12, weight: .semibold)
    static let bundleID = Font.system(size: 11, design: .monospaced)
}

// MARK: - Space and corners

enum SkySpace {
    static let hair: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
}

enum SkyRadius {
    /// The floating slab: a one-line slab is a capsule.
    static let slab: CGFloat = 24
    static let card: CGFloat = 12
    static let note: CGFloat = 12
    static let keycap: CGFloat = 5
    static let field: CGFloat = 8
}

enum SkySize {
    static let orb: CGFloat = 30
    static let stripOrb: CGFloat = 22
    static let restingOrb: CGFloat = 20
    static let heroOrb: CGFloat = 56
    static let sheetOrb: CGFloat = 40
    /// The round symbol in front of a settings row.
    static let dot: CGFloat = 20
    /// Between the two slabs of a running task and a reply given beside it.
    static let slabGap: CGFloat = 8
}

// MARK: - Movement

/// Movement says what changed, then stops: nothing moves at rest, and nothing at all with Reduce Motion.
public enum SkyMotion {
    /// The slab opening, growing or closing back to the pill (`BarGlide`).
    public static let glide: TimeInterval = 0.32
    /// The hour changing in the orb.
    static let hour = Animation.smooth(duration: 0.35)
    /// Words forming: from this…
    static let formingMin: TimeInterval = 0.18
    /// …to this, whatever the length.
    static let formingMax: TimeInterval = 0.55
    static let formingPerCharacter: TimeInterval = 0.011
    /// How many characters are half-formed at once.
    static let formingEdge: Double = 14
    /// Frames a second of the orb's slow movements (listening, thinking).
    static let orbFrameInterval: TimeInterval = 1 / 30
    /// A cloud crosses the orb in this time while OnlySky thinks.
    static let cloudCrossing: TimeInterval = 4.2

    static func forming(characters: Int) -> TimeInterval {
        min(formingMax, max(formingMin, Double(characters) * formingPerCharacter))
    }
}
