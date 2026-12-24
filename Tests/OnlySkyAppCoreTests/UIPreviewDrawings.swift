// Test-only pictures of what OnlySky draws over the apps (`draw_on_screen`), placed by the real geometry over the drawn backdrops. Opt-in and
// offscreen as in `UIPreviewRenderer`.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyModels
import SwiftUI
import Testing
@testable import OnlySkyAppCore

private struct DrawingStage: View {
    let backdrop: Backdrop
    let dark: Bool
    let display: DrawingsDisplay
    let size: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            BackdropView(kind: backdrop, dark: dark).frame(width: size.width, height: size.height)
            ForEach(Array(display.marks.enumerated()), id: \.offset) { _, mark in
                DrawnMarkView(mark: mark).offset(x: mark.frame.minX, y: mark.frame.minY)
            }
            if let card = display.card {
                DrawnCardView(card: card.card, size: card.frame.size)
                    .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
                    .offset(x: card.frame.minX, y: card.frame.minY)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }
}

@Suite("UI previews: drawings", .enabled(if: PreviewOutput.isEnabled), .inEachLanguage)
@MainActor
struct UIPreviewDrawingTests {
    private static let size = CGSize(width: 900, height: 560)

    private static func display(_ scene: ScreenDrawing) -> DrawingsDisplay {
        let model = DrawingsModel()
        let frame = CGRect(origin: .zero, size: size)
        model.screens = { [DrawingScreen(frame: frame, visible: frame)] }
        model.apply(.drawings(scene))
        return model.display
    }

    private static var marks: [ScreenDrawing.Mark] { [
        .init(.circle(CGRect(x: 60, y: 60, width: 190, height: 24)), colour: .red), .init(.label(tr("Primo errore", "First mistake"), at: CGPoint(x: 155, y: 126)), colour: .red),
        .init(.rectangle(CGRect(x: 60, y: 180, width: 220, height: 70)), colour: .blue), .init(.underline(CGRect(x: 60, y: 300, width: 220, height: 20)), colour: .green),
        .init(.arrow(from: CGPoint(x: 480, y: 470), to: CGPoint(x: 330, y: 330)), colour: .orange), .init(.label(tr("Il totale è qui", "The total is here"), at: CGPoint(x: 480, y: 492)), colour: .orange),
        .init(.circle(CGRect(x: 420, y: 250, width: 24, height: 24)), colour: .blue), .init(.arrow(from: CGPoint(x: 560, y: 262), to: CGPoint(x: 470, y: 262)), colour: .blue),
    ] }
    private static var cards: [(String, ScreenDrawing.Card)] { [
        ("checklist", .init(title: tr("Prima di partire", "Before you leave"), rows: [
            .init(tr("Passaporto e biglietti", "Passport and tickets"), done: true), .init(tr("Caricabatterie", "Chargers"), done: true), .init(tr("Chiudere il gas e abbassare le tapparelle di tutta la casa", "Turn off the gas and close the blinds all over the house"), done: false),
            .init(tr("Chiamare Marta", "Call Emma"), done: false), .init(tr("Il taxi arriva alle 7:40", "The taxi comes at 7:40")),
        ], colour: .blue)),
        ("score", .init(title: tr("Punteggio", "Score"), rows: [.init(tr("Marco  12", "Alex  12")), .init(tr("Giulia  9", "Mia  9")), .init(tr("Serve Marco", "Alex to serve"))], colour: .orange)),
        ("title", .init(title: tr("Passo 2 di 5", "Step 2 of 5"), colour: .green)),
    ] }

    @Test("Marks and cards over a page, an editor, a photo and a plain desktop, light and dark")
    func drawings() throws {
        for (index, backdrop) in Backdrop.allCases.enumerated() {
            for dark in [false, true] {
                let (name, card) = Self.cards[index % Self.cards.count]
                let stage = DrawingStage(backdrop: backdrop, dark: dark, display: Self.display(.init(marks: Self.marks, card: card)), size: Self.size)
                try OffscreenRenderer.picture(stage, name: "drawings-\(backdrop.rawValue)-\(name)-\(dark ? "dark" : "light")", dark: dark)
            }
        }
        let full = ScreenDrawing.Card(
            title: tr("Una scheda piena, con un titolo lungo che va su due righe", "A full card, with a long title that takes up two lines"), rows: (1...8).map { .init(tr("Riga numero \($0), abbastanza lunga da andare a capo", "Row number \($0), long enough to wrap onto the next line"), done: $0 < 4) }
        )
        let stage = DrawingStage(backdrop: .page, dark: false, display: Self.display(.init(card: full)), size: Self.size)
        try OffscreenRenderer.picture(stage, name: "drawings-full-card", dark: false)
    }
}
