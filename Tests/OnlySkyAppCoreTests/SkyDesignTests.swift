// The design system's promises: text is readable in the worst case (4.5:1), marks are visible (3:1), nothing
// moves at rest, and the pieces the views share behave as they say.
import AppKit
import OnlySkyContract
import OnlySkyKit
import SwiftUI
import Testing
@testable import OnlySkyAppCore

private struct RGB {
    var r, g, b: Double

    init(_ r: Double, _ g: Double, _ b: Double) { (self.r, self.g, self.b) = (r, g, b) }

    init(_ color: NSColor) {
        let srgb = color.usingColorSpace(.sRGB) ?? .black
        self.init(Double(srgb.redComponent), Double(srgb.greenComponent), Double(srgb.blueComponent))
    }

    /// `top` at `opacity` over this.
    func under(_ top: RGB, _ opacity: Double) -> RGB {
        RGB(r + (top.r - r) * opacity, g + (top.g - g) * opacity, b + (top.b - b) * opacity)
    }

    var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    func contrast(_ other: RGB) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

/// Light and dark, each with and without Increase Contrast.
private let looks: [(name: String, isDark: Bool, highContrast: Bool)] = [
    ("light", false, false), ("dark", true, false), ("light, high contrast", false, true), ("dark, high contrast", true, true),
]

@Suite("Design system")
@MainActor
struct SkyDesignTests {
    private static let texts: [(String, SkyColor.Shades)] = [
        ("text", SkyColor.textShades), ("secondary", SkyColor.secondaryShades), ("accent", SkyColor.accentShades), ("warning", SkyColor.warningShades),
        ("error", SkyColor.errorShades), ("turn", SkyColor.turnShades), ("success", SkyColor.successShades),
    ]

    @Test("Every text colour is over 4.5:1 on the slab, over pure white and pure black, with any hour's light on it", arguments: looks)
    func slabContrast(look: (name: String, isDark: Bool, highContrast: Bool)) {
        func color(_ shades: SkyColor.Shades) -> RGB { RGB(SkyColor.rgb(shades.hex(isDark: look.isDark, highContrast: look.highContrast))) }
        for behind in [RGB(1, 1, 1), RGB(0, 0, 0)] {
            // Increase Contrast: the slab is solid.
            let ground = behind.under(color(SkyColor.slabShades), look.highContrast ? 1 : SkyOpacity.slabVeil)
            for hour in SkyHour.allCases {
                let lit = ground.under(RGB(SkyColor.rgb(hour.stops[1])), look.highContrast ? 0 : SkyOpacity.glow)
                for (name, shades) in Self.texts {
                    let contrast = color(shades).contrast(lit)
                    // The check mark is a drawing, not text.
                    #expect(contrast >= (name == "success" ? 3 : 4.5), "\(name) in \(look.name), \(hour): \(contrast)")
                }
            }
        }
    }

    @Test("Every text colour is over 4.5:1 in the windows, on their cards, and on the approval panel's tinted rows", arguments: looks)
    func windowContrast(look: (name: String, isDark: Bool, highContrast: Bool)) {
        func color(_ shades: SkyColor.Shades) -> RGB { RGB(SkyColor.rgb(shades.hex(isDark: look.isDark, highContrast: look.highContrast))) }
        let window = color(SkyColor.windowShades)
        for (ground, name) in [(window, "window"), (color(SkyColor.cardShades), "card")] {
            for (text, shades) in Self.texts {
                let contrast = color(shades).contrast(ground)
                #expect(contrast >= 4.5, "\(text) on \(name) in \(look.name): \(contrast)")
            }
            #expect(color(SkyColor.controlShades).contrast(ground) >= 4.5, "control on \(name) in \(look.name)")
        }
        let appRow = window.under(RGB(SkyColor.rgb(SkyHour.sunset.stops[2])), 0.16)
        let footer = window.under(color(SkyColor.textShades), 0.045)
        for ground in [appRow, footer, color(SkyColor.raisedShades)] {
            for shades in [SkyColor.textShades, SkyColor.secondaryShades, SkyColor.accentShades] {
                #expect(color(shades).contrast(ground) >= 4.5, "tinted rows in \(look.name)")
            }
        }
    }

    @Test("The edge of the box to scroll is seen on the card and against its own inside (3:1), in both looks")
    func edge() {
        for isDark in [false, true] {
            for highContrast in [false, true] {
                func colour(_ shades: SkyColor.Shades) -> RGB { RGB(SkyColor.rgb(shades.hex(isDark: isDark, highContrast: highContrast))) }
                for ground in [SkyColor.cardShades, SkyColor.windowShades] {
                    #expect(colour(SkyColor.edgeShades).contrast(colour(ground)) >= 3)
                }
            }
        }
    }

    @Test("White reads on Guida's note (4.5:1) and shows on the orb in every hour (3:1)")
    func whiteOnSky() {
        let white = RGB(1, 1, 1)
        #expect(white.contrast(RGB(SkyColor.rgb(0x1C6BDB))) >= 4.5)
        #expect(white.contrast(RGB(SkyColor.rgb(0x1254B8))) >= 4.5)
        for hour in SkyHour.allCases {
            #expect(white.contrast(RGB(SkyColor.rgb(hour.stops[1]))) >= 3, "\(hour)")
        }
    }

    @Test("The orb moves only while OnlySky listens or thinks")
    func orbIsStillAtRest() {
        let marks: [BarContent.Mark] = [.resting, .listening, .thinking, .acting, .awaiting, .question, .reply, .warning, .error, .done, .background, .ignored, .yourTurn, .paused, .dictating]
        #expect(marks.filter(SkyOrb.moves) == [.listening, .thinking])
    }

    @Test("The voice bars keep inside the orb and never go flat")
    func wave() {
        for step in 0..<400 {
            for level in SkyWave.levels(at: Double(step) / 13) { #expect((0.15...1).contains(level)) }
        }
        #expect(SkyWave.still.count == SkyWave.count)
    }

    @Test("Words form in 0.18…0.55 s, whatever their number")
    func forming() {
        #expect(SkyMotion.forming(characters: 1) == SkyMotion.formingMin)
        #expect(SkyMotion.forming(characters: 30) == 30 * SkyMotion.formingPerCharacter)
        #expect(SkyMotion.forming(characters: 5000) == SkyMotion.formingMax)
    }

    @Test("Each state has its own menu-bar icon: a template, outlined when OnlySky is free, full when it is busy")
    func statusIcons() {
        let looks = [
            StatusIcon.look(state: .idle, continuousListening: false), StatusIcon.look(state: .idle, continuousListening: true),
            StatusIcon.look(state: .background, continuousListening: true), StatusIcon.look(state: .listening, continuousListening: true),
            StatusIcon.look(state: .thinking, continuousListening: true), StatusIcon.look(state: .acting, continuousListening: true),
            StatusIcon.look(state: .awaitingConfirmation, continuousListening: true),
        ]
        #expect(Set(looks.map { "\($0)" }).count == looks.count)
        #expect(looks.map(\.filled) == [false, false, false, true, true, true, true])
        let image = StatusIcon.image(state: .acting, continuousListening: false)
        #expect(image.isTemplate)
        #expect(image.size == StatusIcon.size)
    }

    @Test("The ring's dashes start and end at the strip's ends, evenly")
    func ringDashes() {
        for length in stride(from: CGFloat(21), through: 900, by: 7.5) {
            let (starts, dash) = RingDashes.dashes(along: length)
            #expect(starts.first == 0)
            #expect(abs((starts.last ?? 0) + dash - length) < 0.001)
            for (a, b) in zip(starts, starts.dropFirst()) { #expect(b - a > dash) }
        }
        #expect(RingDashes.dashes(along: 8).starts == [0])
    }
}

@Suite("The bar's window gliding")
struct BarGlideTests {
    private let pill = CGRect(x: 600, y: 64, width: 108, height: 32)
    private let slab = CGRect(x: 504, y: 64, width: 300, height: 56)

    @Test("From one end to the other, always between them, never back, on time")
    func path() {
        for glide in [BarGlide(from: pill, to: slab), BarGlide(from: slab, to: pill)] {
            #expect(glide.frame(at: 0) == glide.from)
            #expect(glide.frame(at: SkyMotion.glide) == glide.to)
            #expect(glide.isDone(at: SkyMotion.glide))
            let outer = glide.from.union(glide.to), inner = glide.from.intersection(glide.to)
            var last = glide.from.width
            for step in 0...100 {
                let frame = glide.frame(at: SkyMotion.glide * Double(step) / 100)
                #expect(outer.contains(frame))
                #expect(frame.contains(inner))
                #expect(glide.to.width > glide.from.width ? frame.width >= last : frame.width <= last)
                #expect(frame.width * 2 == (frame.width * 2).rounded())
                last = frame.width
            }
        }
    }

    private func display(_ content: BarContent, keepOut: [CGRect] = [], avoid: [CGRect] = []) -> BarDisplay {
        BarDisplay(content: content, keepOut: keepOut, avoid: avoid)
    }

    @Test("Only when nothing must be kept clear, beside no reply, and movement is welcome")
    func allowed() {
        let content = BarContent.resting
        #expect(BarGlide.isAllowed(from: content, to: display(content), reduceMotion: false))
        #expect(!BarGlide.isAllowed(from: content, to: display(content), reduceMotion: true))
        #expect(!BarGlide.isAllowed(from: nil, to: display(content), reduceMotion: false))
        #expect(!BarGlide.isAllowed(from: content, to: display(content, keepOut: [pill]), reduceMotion: false))
        #expect(!BarGlide.isAllowed(from: content, to: display(content, avoid: [pill]), reduceMotion: false))
        var beside = content
        beside.asides = [BarAsideLine(text: "Domani piove.", isWriting: false)]
        #expect(!BarGlide.isAllowed(from: content, to: display(beside), reduceMotion: false))
        #expect(!BarGlide.isAllowed(from: beside, to: display(content), reduceMotion: false))
    }
}

@Suite("The bar's layout")
@MainActor
struct BarLayoutTests {
    private func content(_ events: [SessionEvent]) throws -> BarContent {
        let model = BarModel(scheduler: ManualScheduler())
        for event in events { model.apply(event) }
        return try #require(model.display?.content)
    }

    private let long = String(repeating: "Il treno parte da Milano e arriva a Parigi nel pomeriggio. ", count: 14)

    @Test("No word is lost: «Ci penso…» after an action joins the detail in the small line")
    func statusJoinsDetail() throws {
        let press = Action.press(4)
        let working = try content([.heard("attiva il Bluetooth"), .state(.thinking), .willPerform(press, frame: nil), .performed(press, .ok)])
        let text = try #require(working.text)
        #expect(BarLayout.isStatus(working))
        #expect(BarLayout.smallLine(working)?.hasPrefix(text) == true)
        let thinking = try content([.heard("attiva il Bluetooth"), .state(.thinking)])
        #expect(!BarLayout.isStatus(thinking))
        #expect(BarLayout.smallLine(thinking) == thinking.detail)
    }

    @Test("White words on the panel's sky are over 4.5:1 down to where they end, whatever the hour")
    func headContrast() {
        let ends = 0.75, hours: [SkyHour] = [.day, .morning, .blueHour, .noon, .sunset]
        for hour in hours {
            let stops = hour.stops.map { RGB(SkyColor.rgb($0)) }
            for place in stride(from: 0.25, through: ends, by: 0.05) {
                let ground = stops[0].under(stops[1], place / Double(MenuHeadView.places[1])).under(RGB(0, 0, 0), MenuHeadView.shade)
                #expect(ground.contrast(RGB(1, 1, 1)) >= 4.5, "\(hour) at \(place): \(ground.contrast(RGB(1, 1, 1)))")
            }
            // The words of the white button are of the sky's own colour.
            #expect(stops[0].contrast(RGB(1, 1, 1)) >= 4.5, "\(hour)")
        }
    }

    @Test("In the panel, words are over 4.5:1 on the field, the raised mode and a tile that is on", arguments: looks)
    func panelContrast(look: (name: String, isDark: Bool, highContrast: Bool)) {
        func color(_ shades: SkyColor.Shades) -> RGB { RGB(SkyColor.rgb(shades.hex(isDark: look.isDark, highContrast: look.highContrast))) }
        for (text, ground, name) in [
            (SkyColor.textShades, SkyColor.fieldShades, "typed"), (SkyColor.secondaryShades, SkyColor.fieldShades, "placeholder"),
            (SkyColor.textShades, SkyColor.raisedShades, "mode"),
        ] {
            let contrast = color(text).contrast(color(ground))
            #expect(contrast >= 4.5, "\(name) in \(look.name): \(contrast)")
        }
        let tile = color(SkyColor.cardShades).under(color(SkyColor.accentShades), MenuPanelLayout.onTint)
        #expect(color(SkyColor.textShades).contrast(tile) >= 4.5 && color(SkyColor.accentShades).contrast(tile) >= 3, "tile in \(look.name)")
    }

    @Test("A finished reply over 6 lines says where the rest is; a short one, or one being written, does not")
    func rest() throws {
        let cut = try content([.heard("come arrivo a Parigi?"), .state(.idle), .spoke(long)])
        #expect(BarLayout.showsRest(cut))
        let short = try content([.heard("come arrivo a Parigi?"), .state(.idle), .spoke("In treno.")])
        #expect(!BarLayout.showsRest(short))
        let writing = try content([.heard("come arrivo a Parigi?"), .state(.thinking), .replyPartial(long)])
        #expect(!BarLayout.showsRest(writing))
        #expect(BarLayout.restText.contains(StatusMenuLabels.lastReply) && BarLayout.restText.contains("continua a leggere"))
        // Whole under a list of short lines too.
        let list = try content([.heard("elenco"), .state(.idle), .spoke((1...20).map { "\($0). Milano" }.joined(separator: "\n"))])
        #expect(BarLayout.showsRest(list))
        let room = BarLayout.textWidth(inBar: BarLayout.width(for: list))
        #expect((BarLayout.restText as NSString).size(withAttributes: [.font: BarType(.standard).detail]).width <= room)
    }

    @Test("The window's still copy measures what is shown: within the bar's widths, a line never wraps before the widest bar")
    func widths() throws {
        for events in [
            [.heard("che tempo fa?"), .state(.idle), .spoke("Domani a Roma ci sono 14 gradi e un po' di pioggia.")],
            [.heard("che tempo fa?"), .state(.idle), .spoke(long)], [.state(.listening)],
        ] as [[SessionEvent]] {
            let content = try content(events)
            let width = BarLayout.width(for: content)
            let size = NSHostingView(rootView: BarView(content: content)).fittingSize
            #expect(size.width == width)
            #expect((BarGeometry.minWidth...BarGeometry.maxWidth).contains(width))
            if let text = content.text, width < BarGeometry.maxWidth {
                #expect(BarLayout.lines(of: text, font: SkyType.reply, width: BarLayout.textWidth(inBar: width)) == 1)
            }
        }
    }
}

@Suite("The settings' tab strip")
@MainActor
struct SettingsTabStripTests {
    @Test("⌃⇥ and ⌃⇧⇥ go round the tabs")
    func round() {
        #expect(SettingsTabStrip.next(after: .general, by: 1) == .voice)
        #expect(SettingsTabStrip.next(after: .apiKey, by: 1) == .general)
        #expect(SettingsTabStrip.next(after: .general, by: -1) == .apiKey)
    }

    @Test("The keys reach the strip: a window that is never shown gets ⌃⇥ as a key equivalent")
    func keys() throws {
        var chosen: [SettingsTab] = []
        let host = NSHostingView(rootView: SettingsTabStrip(tab: .voice) { chosen.append($0) }.frame(width: 560))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 60), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        for (flags, characters) in [(NSEvent.ModifierFlags.control, "\t"), ([.control, .shift], "\u{19}")] {
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 48
            ))
            #expect(window.performKeyEquivalent(with: event), "\(flags)")
        }
        #expect(chosen == [.safety, .general])
        window.contentView = nil
    }
}
