// Test-only pictures of the numbers over the controls («mostra i numeri»), placed by the real geometry over a dense page drawn here: a toolbar,
// a sidebar, links, fields, a table. Opt-in and offscreen as in `UIPreviewRenderer`.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import SwiftUI
import Testing
@testable import OnlySkyAppCore

/// Something drawn on the page, and what the table would say of it.
private struct Piece {
    enum Kind { case icon(String), button(String), link(String), field(String), row(String), text(String) }
    let kind: Kind
    let frame: CGRect

    var text: String {
        switch kind {
        case .icon: ""
        case .button(let text), .link(let text), .field(let text), .row(let text), .text(let text): text
        }
    }
}

private enum DensePage {
    static let size = CGSize(width: 1100, height: 640)

    static var pieces: [Piece] {
        var pieces: [Piece] = []
        func add(_ kind: Piece.Kind, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
            pieces.append(Piece(kind: kind, frame: CGRect(x: x, y: y, width: width, height: height)))
        }
        for (index, icon) in ["chevron.left", "chevron.right", "arrow.clockwise", "house"].enumerated() { add(.icon(icon), 80 + CGFloat(index) * 34, 12, 28, 28) }
        add(.field("esempio.it/viaggi"), 236, 12, 560, 28)
        for (index, icon) in ["square.and.arrow.up", "plus", "square.on.square", "gearshape", "person.crop.circle", "ellipsis"].enumerated() { add(.icon(icon), 830 + CGFloat(index) * 34, 12, 28, 28) }
        let folders = [tr("In arrivo", "Inbox"), tr("Preferiti", "Favourites"), tr("Inviati", "Sent"), tr("Bozze", "Drafts"), tr("Archivio", "Archive"), tr("Cestino", "Bin"), tr("Lavoro", "Work"), tr("Viaggi", "Travel"), tr("Ricevute", "Receipts"), tr("Famiglia", "Family")]
        for (index, name) in folders.enumerated() { add(.row(name), 0, 60 + CGFloat(index) * 28, 180, 28) }
        for (index, name) in [tr("Voli", "Flights"), tr("Treni", "Trains"), tr("Hotel", "Hotels"), tr("Auto", "Cars"), tr("Offerte", "Offers"), tr("Aiuto", "Help")].enumerated() { add(.link(name), 210 + CGFloat(index) * 62, 64, 48, 18) }
        add(.text(tr("Dove vuoi andare?", "Where to?")), 210, 98, 260, 26)
        add(.field(tr("Partenza", "From")), 210, 134, 180, 30)
        add(.field(tr("Arrivo", "To")), 398, 134, 180, 30)
        add(.icon("arrow.left.arrow.right"), 584, 135, 28, 28)
        add(.button(tr("Cerca", "Search")), 624, 134, 90, 30)
        add(.button(tr("Solo andata", "One way")), 722, 134, 110, 30)
        for index in 0..<9 {
            let y = 190 + CGFloat(index) * 48
            add(.text(tr("Milano – Lisbona, volo \(index + 101)", "Milan – Lisbon, flight \(index + 101)")), 210, y + 4, 240, 18)
            add(.text(tr("Diretto, 2 ore e 50", "Direct, 2h 50")), 210, y + 22, 160, 15)
            add(.link(tr("Dettagli", "Details")), 470, y + 8, 56, 18)
            add(.link(tr("Bagagli", "Bags")), 536, y + 8, 50, 18)
            add(.icon("heart"), 640, y + 4, 24, 24)
            add(.icon("bell"), 668, y + 4, 24, 24)
            add(.button("€ \(index * 7 + 84)"), 722, y + 2, 90, 28)
        }
        for index in 0..<8 { add(.row(tr("Suggerimento \(index + 1)", "Suggestion \(index + 1)")), 860, 98 + CGFloat(index) * 30, 220, 30) }
        return pieces
    }

    static func shown(at origin: CGPoint = .zero) -> ShownNumbers {
        var shown = ShownNumbers()
        for piece in pieces {
            let frame = piece.frame.offsetBy(dx: origin.x, dy: origin.y)
            if case .text = piece.kind {
                shown.texts.append(frame)
            } else {
                shown.controls.append(.init(number: shown.controls.count + 1, frame: frame, textLength: piece.text.count))
            }
        }
        shown.controls = Array(shown.controls.prefix(80))
        return shown
    }
}

private struct DensePageView: View {
    let dark: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            dark ? Color(white: 0.12) : .white
            (dark ? Color(white: 0.17) : Color(white: 0.95)).frame(width: 180)
            (dark ? Color(white: 0.2) : Color(white: 0.9)).frame(height: 52)
            ForEach(Array(DensePage.pieces.enumerated()), id: \.offset) { _, piece in
                view(piece.kind).frame(width: piece.frame.width, height: piece.frame.height).offset(x: piece.frame.minX, y: piece.frame.minY)
            }
        }
        .foregroundStyle(dark ? Color.white : .black)
        .frame(width: DensePage.size.width, height: DensePage.size.height, alignment: .topLeading)
    }

    private var fill: Color { dark ? Color(white: 0.28) : Color(white: 0.86) }

    @ViewBuilder
    private func view(_ kind: Piece.Kind) -> some View {
        switch kind {
        case .icon(let name): Image(systemName: name).font(.system(size: 14))
        case .button(let title): Text(verbatim: title).font(.system(size: 13, weight: .medium)).frame(maxWidth: .infinity, maxHeight: .infinity).background(fill, in: RoundedRectangle(cornerRadius: 6))
        case .link(let title): Text(verbatim: title).font(.system(size: 13)).foregroundStyle(dark ? Color(red: 0.5, green: 0.75, blue: 1) : .blue).frame(maxWidth: .infinity, alignment: .leading)
        case .field(let text):
            Text(verbatim: text).font(.system(size: 13)).padding(.leading, 10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.gray.opacity(0.6)))
        case .row(let text): Text(verbatim: text).font(.system(size: 13)).padding(.leading, 26).frame(maxWidth: .infinity, alignment: .leading)
        case .text(let text): Text(verbatim: text).font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

@Suite("UI previews: numbers", .enabled(if: PreviewOutput.isEnabled), .inEachLanguage)
@MainActor
struct UIPreviewNumbersTests {
    private static func boards(_ shown: ShownNumbers, _ screens: [CGRect]) -> [NumberBoard] {
        let model = NumbersModel()
        model.screens = { screens }
        model.apply(.numbers(shown))
        return model.boards
    }

    @Test("A dense page, light and dark, with Increase Contrast, and over two displays")
    func numbers() throws {
        let area = CGRect(origin: .zero, size: DensePage.size)
        for dark in [false, true] {
            for strong in [false, true] {
                let stage = Stage(dark: dark, boards: Self.boards(DensePage.shown(), [area]), displays: [area], pages: [.zero])
                try OffscreenRenderer.picture(stage.environment(\._colorSchemeContrast, strong ? .increased : .standard), name: "numbers-page\(strong ? "-contrast" : "")-\(dark ? "dark" : "light")", dark: dark, highContrast: strong)
            }
        }
        // The window is on the second display, which starts higher up and to the right of the first.
        let first = CGRect(x: 0, y: 0, width: 700, height: 640), origin = CGPoint(x: 740, y: 60)
        let other = CGRect(x: 740, y: 60, width: 1100, height: 640)
        let stage = Stage(dark: false, boards: Self.boards(DensePage.shown(at: origin), [first, other]), displays: [first, other], pages: [origin])
        try OffscreenRenderer.picture(stage, name: "numbers-second-display-light", dark: false, scale: 1.5)
    }

    private struct Stage: View {
        let dark: Bool
        let boards: [NumberBoard]
        let displays: [CGRect]
        let pages: [CGPoint]

        var body: some View {
            let whole = displays.reduce(CGRect.zero) { $0.union($1) }
            ZStack(alignment: .topLeading) {
                Color.black
                ForEach(Array(displays.enumerated()), id: \.offset) { _, display in
                    PlainBackdrop(dark: dark).frame(width: display.width, height: display.height).offset(x: display.minX, y: display.minY)
                }
                ForEach(Array(pages.enumerated()), id: \.offset) { _, origin in DensePageView(dark: dark).offset(x: origin.x, y: origin.y) }
                ForEach(Array(boards.enumerated()), id: \.offset) { _, board in NumberBadgesView(board: board).offset(x: board.frame.minX, y: board.frame.minY) }
            }
            .frame(width: whole.width, height: whole.height, alignment: .topLeading)
            .clipped()
        }
    }
}
