// Test-only previews of the live board, opt-in like `UIPreviewRenderer` and never shipped: the board at its first size
// over a drawn desktop, with the diagrams people make; moments of a glide; the accessibility looks; the picture that is copied.
//     ONLYSKY_UI_PREVIEWS=<folder> swift test --filter UIPreviewBoard
import AppKit
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import SwiftUI
import Testing
@testable import OnlySkyAppCore

enum BoardScenes {
    static var steps: String {
        tr(
            """
            title Lancio del prodotto
            node a start Idea
            node b step Si raccolgono i pareri di dieci clienti
            node c step Prototipo
            node d step Prova con i clienti
            node e step Correzioni
            node f start Lancio a marzo
            link a b
            link b c
            link c d
            link d e
            link e f
            """,
            """
            title Product launch
            node a start Idea
            node b step Ask ten customers what they think
            node c step Prototype
            node d step Try it with customers
            node e step Fix what doesn’t work
            node f start Launch in March
            link a b
            link b c
            link c d
            link d e
            link e f
            """
        )
    }

    static var cycle: String {
        tr(
            """
            title Come si approva una spesa
            node a start Richiesta
            node b data Modulo di spesa
            node c choice Sotto i 500 euro?
            node d step Paga l'ufficio acquisti
            node e step La guarda il responsabile
            node f choice Approvata?
            node g start Rimborso in busta paga
            node h note Di solito due giorni
            link a b
            link b c
            link c d sì
            link c e no
            link e f
            link f d sì
            link f b no, si corregge
            link d g
            link h e
            """,
            """
            title How an expense gets approved
            node a start Request
            node b data Expense form
            node c choice Under $500?
            node d step Purchasing pays it
            node e step The manager looks at it
            node f choice Approved?
            node g start Refund with your paycheck
            node h note Usually two days
            link a b
            link b c
            link c d yes
            link c e no
            link e f
            link f d yes
            link f b no, correct it
            link d g
            link h e
            """
        )
    }

    static var right: String {
        tr(
            """
            layout right
            title Il ciclo dell'acqua
            node a start Mare
            node b step Evaporazione
            node c step Condensazione nelle nuvole
            node d step Pioggia e neve
            node e data Fiumi
            node f data Falde
            link a b il sole scalda
            link b c
            link c d
            link d e scorre
            link d f filtra
            link e a
            """,
            """
            layout right
            title The water cycle
            node a start Sea
            node b step Evaporation
            node c step Condensation in the clouds
            node d step Rain and snow
            node e data Rivers
            node f data Groundwater
            link a b the sun heats it
            link b c
            link c d
            link d e flows
            link d f seeps
            link e a
            """
        )
    }

    static var map: String {
        let branches = AppLanguage.current == .italian ? [
            ("Volo", ["Orari", "Bagaglio a mano", "Prezzi", "Scalo a Doha"]), ("Alloggio", ["Hotel a Shinjuku", "Ryokan", "Una notte in tempio"]),
            ("Cibo", ["Ramen", "Mercato del pesce", "Allergie di Marta", "Cena dell'ultima sera"]), ("Musei", ["Ghibli", "Museo nazionale", "teamLab"]),
            ("Documenti", ["Passaporti", "Assicurazione", "Patente internazionale"]), ("Soldi", ["Contanti", "Carta senza commissioni"]),
        ] : [
            ("Flight", ["Times", "Carry-on bag", "Prices", "Layover in Doha"]), ("Places to stay", ["Hotel in Shinjuku", "Ryokan", "A night in a temple"]),
            ("Food", ["Ramen", "Fish market", "Emma’s allergies", "Dinner on the last night"]), ("Museums", ["Ghibli", "National Museum", "teamLab"]),
            ("Documents", ["Passports", "Insurance", "International license"]), ("Money", ["Cash", "Card with no fees"]),
        ]
        var lines = ["layout map", tr("title Viaggio in Giappone", "title Trip to Japan"), tr("node r start Giappone, dieci giorni", "node r start Japan, ten days")]
        for (index, branch) in branches.enumerated() {
            lines += ["node b\(index) step \(branch.0)", "link r b\(index)"]
        }
        for (index, branch) in branches.enumerated() {
            for (leaf, name) in branch.1.enumerated() where lines.filter({ $0.hasPrefix("node") }).count < 25 {
                lines += ["node b\(index)l\(leaf) \(name == tr("Allergie di Marta", "Emma’s allergies") ? "note" : "step") \(name)", "link b\(index) b\(index)l\(leaf)"]
            }
        }
        return lines.joined(separator: "\n")
    }

    static var smallMap: String {
        tr(
            """
            layout map
            title Perché le vendite calano
            node r start Vendite in calo
            node a step Prezzi più alti dei concorrenti
            node b step Meno visite al sito
            node c step Consegne lente
            node d data Dati di novembre
            node a1 step Sconto per chi torna
            node b1 step Pubblicità ferma da ottobre
            node c1 choice Cambiare corriere?
            link r a
            link r b
            link r c
            link r d si vede nei
            link a a1
            link b b1
            link c c1
            link b1 d confermato dai
            """,
            """
            layout map
            title Why sales are falling
            node r start Falling sales
            node a step Prices higher than competitors’
            node b step Fewer visits to the site
            node c step Slow deliveries
            node d data November numbers
            node a1 step Discount for returning customers
            node b1 step Ads paused since October
            node c1 choice Change carrier?
            link r a
            link r b
            link r c
            link r d as seen in
            link a a1
            link b b1
            link c c1
            link b1 d confirmed by the
            """
        )
    }

    static var ideas: String {
        tr(
            """
            title Regali per la nonna
            node i1 step Un libro di ricette
            node i2 step Foto dei nipoti in cornice
            node i3 step Una pianta
            node i4 step Corso di acquerello
            node i5 step Pantofole calde
            node i6 choice Un gattino?
            node i7 step Abbonamento a teatro
            node i8 step Plaid
            node i9 step Una giornata alle terme con le amiche di sempre
            node i10 note Non i cioccolatini: preferisce la frutta
            node i11 step Radio nuova
            node i12 step Lampada da lettura
            """,
            """
            title Gifts for Grandma
            node i1 step A cookbook
            node i2 step Framed photo of the grandchildren
            node i3 step A plant
            node i4 step Watercolor class
            node i5 step Warm slippers
            node i6 choice A kitten?
            node i7 step Theater season ticket
            node i8 step Throw blanket
            node i9 step A spa day with her oldest friends
            node i10 note No chocolates: her blood sugar is high
            node i11 step New radio
            node i12 step Reading lamp
            """
        )
    }

    static var long: String {
        ([tr("title Trasloco", "title Moving house")] + (0..<14).map { tr("node n\($0) \($0 == 0 ? "start" : "step") Passo numero \($0 + 1)", "node n\($0) \($0 == 0 ? "start" : "step") Step number \($0 + 1)") } + (1..<14).map { "link n\($0 - 1) n\($0)" })
            .joined(separator: "\n")
    }
}

/// The board in its window over a drawn desktop.
@MainActor
struct BoardOnStage {
    let scheduler = ManualScheduler()
    let model: BoardModel
    let stage: BoardStage
    let window: CGSize

    init(window: CGSize = CGSize(width: 760, height: 520)) {
        self.window = window
        model = BoardModel(scheduler: scheduler, session: { nil }, copy: { _ in true }, save: { _, _ in })
        stage = BoardStage(model: model, scheduler: scheduler, reduceMotion: { false }, room: BoardView.room(in: window))
    }

    /// Line by line, as it comes.
    @discardableResult
    func draw(_ lines: String, hearing: String = "", phase: BoardStatus.Phase = .drawing) -> Self {
        var diagram = model.display?.diagram ?? BoardDiagram()
        var latest: String?
        for line in lines.split(separator: "\n") {
            guard let edit = BoardEdit(line: String(line)) else { continue }
            diagram.apply(edit)
            if case .node(let node) = edit { latest = node.id }
            model.apply(.board(.init(diagram: diagram, latest: latest, canUndo: true)))
        }
        model.apply(.board(.init(diagram: diagram, phase: phase, latest: latest, canUndo: !diagram.isEmpty)))
        model.apply(.boardHearing(hearing))
        return self
    }

    func settled() -> Self {
        scheduler.advance(by: 2)
        return self
    }

    func view(dark: Bool, backdrop: Backdrop = .plain, margin: CGFloat = 30) -> some View {
        var view = BoardView(model: model, stage: stage, animates: false)
        view.frozen = scheduler.now
        return view
            .frame(width: window.width, height: window.height)
            .background { RoundedRectangle(cornerRadius: SkyRadius.slab).fill(.black).blur(radius: 16).opacity(0.25).offset(y: 8) }
            .padding(margin)
            .background { BackdropView(kind: backdrop, dark: dark) }
            .clipped()
    }
}

@Suite("UI previews of the live board (opt-in)", .enabled(if: PreviewOutput.isEnabled), .inEachLanguage)
@MainActor
struct UIPreviewBoardTests {
    @Test("The board with what people draw on it")
    func boards() throws {
        let heard = tr("e a quel punto se il responsabile dice di no la richiesta torna indietro e si corregge il modulo, altrimenti va avanti", "and at that point if the manager says no the request goes back and the form gets corrected, otherwise it moves on")
        let scenes: [(String, BoardOnStage, Backdrop)] = [
            ("lavagna-1-vuota", BoardOnStage().draw("layout down"), .plain),
            ("lavagna-2-sei-passi", BoardOnStage().draw(BoardScenes.steps, hearing: tr("e poi a marzo si lancia", "and then we launch in March")), .plain),
            ("lavagna-3-scelta-e-ciclo", BoardOnStage().draw(BoardScenes.cycle, hearing: heard), .wallpaper),
            ("lavagna-4-mappa-25", BoardOnStage().draw(BoardScenes.map, hearing: tr("e i soldi, contanti soprattutto", "and money, mostly cash")), .plain),
            ("lavagna-5-dodici-idee", BoardOnStage().draw(BoardScenes.ideas, hearing: ""), .plain),
            ("lavagna-6-verso-destra", BoardOnStage().draw(BoardScenes.right, phase: .stopped(why: nil)), .plain),
            ("lavagna-7-mappa-piccola", BoardOnStage().draw(BoardScenes.smallMap, hearing: tr("lo confermano i dati di novembre", "the November numbers confirm it")), .editor),
            ("lavagna-8-scorre", BoardOnStage().draw(BoardScenes.long, phase: .stopped(why: tr("Impostazioni cambiate: di' «riprendi a disegnare».", "Settings changed: say “keep drawing”."))), .plain),
            ("lavagna-9-stretta", BoardOnStage(window: CGSize(width: 520, height: 360)).draw(BoardScenes.cycle, hearing: heard), .plain),
            ("lavagna-10-grande", BoardOnStage(window: CGSize(width: 1400, height: 1000)).draw(BoardScenes.map), .plain),
        ]
        for (name, board, backdrop) in scenes {
            for dark in [false, true] {
                try OffscreenRenderer.picture(board.settled().view(dark: dark, backdrop: backdrop), name: "\(name)-\(dark ? "dark" : "light")", dark: dark)
            }
        }
    }

    @Test("Moments of a glide: a box comes in under the choice, the others make room")
    func moments() throws {
        let board = BoardOnStage(window: CGSize(width: 560, height: 420))
        board.draw(tr("title Lancio\nnode a start Idea\nnode b choice Piace ai clienti?\nlink a b\nnode c step Si produce\nlink b c sì", "title Launch\nnode a start Idea\nnode b choice Do customers like it?\nlink a b\nnode c step Build it\nlink b c yes")).settled().model.apply(.boardHearing(tr("altrimenti si ricomincia", "otherwise we start over")))
        board.draw(tr("node d step Si ricomincia da capo\nlink b d no", "node d step Start over\nlink b d no"), hearing: tr("altrimenti si ricomincia", "otherwise we start over"))
        var pictures: [AnyView] = []
        for step in [0.0, 0.05, 0.1, 0.24] {
            board.scheduler.advance(by: step)
            let still = try #require(ImageRenderer(content: board.view(dark: false, margin: 14).environment(\.colorScheme, .light)).cgImage)
            pictures.append(AnyView(Image(decorative: still, scale: 1)))
        }
        try OffscreenRenderer.picture(
            VStack(spacing: 0) {
                HStack(spacing: 0) { pictures[0]; pictures[1] }
                HStack(spacing: 0) { pictures[2]; pictures[3] }
            }, name: "lavagna-movimento", dark: false, scale: 1
        )
    }

    @Test("Reduce Transparency and Increase Contrast")
    func accessibility() throws {
        for dark in [false, true] {
            let look = dark ? "dark" : "light"
            let board = BoardOnStage().draw(BoardScenes.cycle, hearing: tr("torna indietro e si corregge", "it goes back and gets corrected")).settled()
            try OffscreenRenderer.picture(
                board.view(dark: dark, backdrop: .wallpaper).environment(\._accessibilityReduceTransparency, true), name: "lavagna-accesso-trasparenza-\(look)", dark: dark
            )
            try OffscreenRenderer.picture(
                board.view(dark: dark, backdrop: .wallpaper).environment(\._colorSchemeContrast, .increased), name: "lavagna-accesso-contrasto-\(look)", dark: dark, highContrast: true
            )
        }
    }

    @Test("The picture that is copied or saved")
    func copied() throws {
        let folder = try #require(PreviewOutput.folder)
        for (name, lines) in [("ciclo", BoardScenes.cycle), ("mappa", BoardScenes.map), ("lunga", BoardScenes.long)] {
            for dark in [false, true] {
                let display = try #require(BoardOnStage().draw(lines).model.display)
                let png = try #require(BoardPicture.png(of: display, isDark: dark))
                try png.write(to: folder.appendingPathComponent(OffscreenRenderer.fileName("lavagna-copiata-\(name)-\(dark ? "dark" : "light")")))
            }
        }
    }
}
