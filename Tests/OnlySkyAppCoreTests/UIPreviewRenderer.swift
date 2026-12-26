// Test-only preview renderer (never shipped): draws OnlySky's OWN SwiftUI views offscreen to PNG files, so the
// look can be checked without launching the app. Each view goes into an `NSHostingView` inside a window that
// is never ordered on screen, and is drawn with `cacheDisplay(in:to:)`: the view's own drawing into a bitmap.
// This is not a screen capture and must not become one (nothing here reads the screen or other windows).
//
// Opt-in: runs only when ONLYSKY_UI_PREVIEWS names an output folder, e.g.
//     ONLYSKY_UI_PREVIEWS=/tmp/onlysky-ui swift test --filter UIPreview
// so the normal test run writes no files. App names and icons in the settings come from Launch Services
// (read only: no app is launched).
import AppKit
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import SwiftUI
import Testing
@testable import OnlySkyAppCore

/// Every picture is drawn in each language: the Italian ones keep their names, the English ones have `-en` before the look
/// («bar-02-listening-en-light»).
struct InEachLanguage: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        for language in AppLanguage.allCases {
            try await AppLanguage.$forced.withValue(language) { try await function() }
        }
    }
}

extension Trait where Self == InEachLanguage {
    static var inEachLanguage: Self { InEachLanguage() }
}

enum PreviewOutput {
    static var folder: URL? {
        ProcessInfo.processInfo.environment["ONLYSKY_UI_PREVIEWS"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
    }

    static var isEnabled: Bool { folder != nil }

    /// The old pictures, for the before/after sheet.
    static var before: URL? {
        ProcessInfo.processInfo.environment["ONLYSKY_UI_BEFORE"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
    }
}

extension LanguageModel {
    /// Everything as the Mac, whose languages are both.
    static func preview() -> LanguageModel {
        LanguageModel(settings: LanguageSettings(), store: InMemoryPreferences(), preferred: [AppLanguage.current.rawValue, "it", "en"]) { _ in }
    }
}

final class PreviewListeningModel: ListeningModelPreparing {
    var isModelOnDisk: Bool { true }
    var downloadDescription: String { "" }
    func prepare() async throws {}
}

private final class KeyLookingWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}

@MainActor
enum OffscreenRenderer {
    enum Failure: Error { case noBitmap(String), emptySize(String), noPNG(String) }

    static func fileName(_ name: String) -> String {
        guard AppLanguage.current == .english else { return name + ".png" }
        for look in ["-light", "-dark"] where name.hasSuffix(look) { return name.dropLast(look.count) + "-en" + look + ".png" }
        return name + "-en.png"
    }

    /// Draws `view` (at its fitting size, or `size`) into `<folder>/<name>.png`; returns the file.
    @discardableResult
    static func render<V: View>(_ view: V, name: String, dark: Bool, size: CGSize? = nil, highContrast: Bool = false) throws -> URL {
        let folder = try #require(PreviewOutput.folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = NSApplication.shared
        let appearance = NSAppearance(named: highContrast
            ? (dark ? .accessibilityHighContrastDarkAqua : .accessibilityHighContrastAqua) : (dark ? .darkAqua : .aqua))
        let host = NSHostingView(rootView: view.environment(\.colorScheme, dark ? .dark : .light).environment(\.appearsActive, true).environment(\.controlActiveState, .key))
        host.appearance = appearance
        let fitting = size ?? host.fittingSize
        guard fitting.width > 0, fitting.height > 0 else { throw Failure.emptySize(name) }
        let frame = NSRect(origin: .zero, size: fitting)
        // A window that is never ordered on screen: it only gives the view a backing scale and an appearance.
        // It says it is the key window, so the controls are drawn as in the window one is using.
        let window = KeyLookingWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.appearance = appearance
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.frame = frame
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw Failure.noBitmap(name) }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw Failure.noPNG(name) }
        let file = folder.appendingPathComponent(fileName(name))
        try png.write(to: file)
        window.contentView = nil
        return file
    }
}

extension OffscreenRenderer {
    /// Draws a pure SwiftUI `view` with `ImageRenderer`: unlike `cacheDisplay` it draws the material's blur, soft
    /// shadows and masks (but no AppKit control).
    @discardableResult
    static func picture<V: View>(_ view: V, name: String, dark: Bool, scale: CGFloat = 2, highContrast: Bool = false) throws -> URL {
        let folder = try #require(PreviewOutput.folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = NSApplication.shared
        var made: CGImage?
        let appearance: NSAppearance.Name = highContrast
            ? (dark ? .accessibilityHighContrastDarkAqua : .accessibilityHighContrastAqua) : (dark ? .darkAqua : .aqua)
        try #require(NSAppearance(named: appearance)).performAsCurrentDrawingAppearance {
            let renderer = ImageRenderer(content: view.environment(\.colorScheme, dark ? .dark : .light))
            renderer.scale = scale
            made = renderer.cgImage.flatMap(sRGB)
        }
        guard let image = made else { throw Failure.noBitmap(name) }
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw Failure.noPNG(name) }
        let file = folder.appendingPathComponent(fileName(name))
        try png.write(to: file)
        return file
    }
}

/// Every picture in one colour space, so that two of them compare.
private func sRGB(_ image: CGImage) -> CGImage? {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
        data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return context.makeImage()
}

/// What lies behind OnlySky's windows in the pictures, drawn in code: a calm desktop, and three busy ones.
enum Backdrop: String, CaseIterable {
    case plain, page, editor, wallpaper
}

struct BackdropView: View {
    let kind: Backdrop
    let dark: Bool

    var body: some View {
        switch kind {
        case .plain: PlainBackdrop(dark: dark)
        case .page: PageBackdrop()
        case .editor: EditorBackdrop()
        case .wallpaper: WallpaperBackdrop()
        }
    }
}

struct PlainBackdrop: View {
    let dark: Bool

    var body: some View {
        LinearGradient(
            colors: dark ? [Color(white: 0.16), Color(red: 0.12, green: 0.14, blue: 0.2)]
                : [Color(red: 0.86, green: 0.89, blue: 0.94), Color(red: 0.93, green: 0.92, blue: 0.95)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
    }
}

/// A bright page: a headline, columns of black text, a photo.
private struct PageBackdrop: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.white
            HStack(alignment: .top, spacing: 26) {
                VStack(alignment: .leading, spacing: 9) {
                    Text(verbatim: tr("Le rotte del vento", "The Wind Routes")).font(.system(size: 34, weight: .bold, design: .serif))
                    paragraph
                    paragraph
                }
                VStack(alignment: .leading, spacing: 9) {
                    LinearGradient(colors: [.orange, .pink, .blue], startPoint: .topLeading, endPoint: .bottomTrailing).frame(height: 96)
                    paragraph
                    paragraph
                }
            }
            .foregroundStyle(.black)
            .padding(18)
            .frame(width: 900, height: 520, alignment: .topLeading)
        }
        .fixedSize()
    }

    private var paragraph: some View {
        Text(verbatim: String(repeating: tr("Partirono all'alba con il mare piatto e le vele ancora chiuse, contando le isole una a una. ", "They left at dawn on a flat sea with the sails still furled, counting the islands one by one. "), count: 4))
            .font(.system(size: 13, design: .serif)).lineSpacing(2)
    }
}

/// A dark code editor, full of coloured text.
private struct EditorBackdrop: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(red: 0.09, green: 0.1, blue: 0.13)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(0..<40, id: \.self) { row in
                    HStack(spacing: 7) {
                        Text(verbatim: String(format: "%2d", row + 1)).foregroundStyle(Color(white: 0.4))
                        Text(verbatim: String(repeating: "  ", count: row % 4) + "let").foregroundStyle(Color(red: 1, green: 0.48, blue: 0.7))
                        Text(verbatim: tr("rotta\(row * 7 % 13)", "route\(row * 7 % 13)")).foregroundStyle(.white)
                        Text(verbatim: tr("= vento.calcola(", "= wind.compute(")).foregroundStyle(Color(red: 0.45, green: 0.8, blue: 1))
                        Text(verbatim: tr("\"isola \(row * 31 % 97)\"", "\"island \(row * 31 % 97)\"")).foregroundStyle(Color(red: 1, green: 0.62, blue: 0.4))
                        Text(verbatim: tr(", nodi: \(row * 17 % 40)) // controlla la corrente", ", knots: \(row * 17 % 40)) // check the current")).foregroundStyle(Color(red: 0.55, green: 0.85, blue: 0.55))
                    }
                    .lineLimit(1)
                }
            }
            .font(.system(size: 13, design: .monospaced))
            .fixedSize()
            .padding(12)
        }
    }
}

/// A colourful desktop picture.
private struct WallpaperBackdrop: View {
    var body: some View {
        GeometryReader { area in
            let w = area.size.width, h = area.size.height
            ZStack {
                LinearGradient(colors: [Color(red: 0.98, green: 0.45, blue: 0.3), Color(red: 0.75, green: 0.2, blue: 0.5), Color(red: 0.12, green: 0.2, blue: 0.55)], startPoint: .top, endPoint: .bottom)
                Circle().fill(Color(red: 1, green: 0.88, blue: 0.5)).frame(width: h * 0.5).position(x: w * 0.3, y: h * 0.34)
                Path { path in
                    path.move(to: CGPoint(x: 0, y: h * 0.62))
                    path.addCurve(to: CGPoint(x: w, y: h * 0.45), control1: CGPoint(x: w * 0.35, y: h * 0.3), control2: CGPoint(x: w * 0.6, y: h * 0.9))
                    path.addLine(to: CGPoint(x: w, y: h)); path.addLine(to: CGPoint(x: 0, y: h))
                }.fill(Color(red: 0.05, green: 0.5, blue: 0.55))
                Path { path in
                    path.move(to: CGPoint(x: 0, y: h * 0.85))
                    path.addCurve(to: CGPoint(x: w, y: h * 0.75), control1: CGPoint(x: w * 0.3, y: h * 0.55), control2: CGPoint(x: w * 0.7, y: h))
                    path.addLine(to: CGPoint(x: w, y: h)); path.addLine(to: CGPoint(x: 0, y: h))
                }.fill(Color(red: 0.95, green: 0.95, blue: 0.3))
            }
        }
    }
}

/// The bar over a backdrop. The shadow is drawn here: on screen the window server draws it.
struct BarStage: View {
    let content: BarContent
    let dark: Bool
    var backdrop = Backdrop.plain
    var margin: CGFloat = 28
    var moment = BarMoment()

    var body: some View {
        BarOnStage(content: content, moment: moment)
            .padding(margin)
            .background { BackdropView(kind: backdrop, dark: dark) }
            .clipped()
            .fixedSize()
    }
}

struct BarOnStage: View {
    let content: BarContent
    var moment = BarMoment()

    var body: some View {
        var bar = BarView(content: content)
        bar.moment = moment
        return bar
            .background {
                ZStack {
                    // The solid look has no material: a clean silhouette.
                    let silhouette = bar.environment(\._accessibilityReduceTransparency, true)
                    silhouette.brightness(-1).blur(radius: 13).opacity(0.26).offset(y: 6)
                    // Only around the bar: a window's shadow is not seen through it.
                    silhouette.blendMode(.destinationOut)
                }
                .compositingGroup()
            }
    }
}

@MainActor
enum BarScenes {
    static var sentence: String { tr("apri le impostazioni del Wi-Fi e attiva il Bluetooth", "open Wi-Fi settings and turn on Bluetooth") }

    /// What the bar shows after these events (the real reducer and model).
    static func content(mode: ExecutionMode = .act, continuous: Bool = false, _ events: [SessionEvent]) -> BarContent? {
        let model = BarModel(scheduler: ManualScheduler())
        model.mode = mode
        model.continuousListening = continuous
        for event in events { model.apply(event) }
        return model.display?.content
    }

    static var all: [(String, BarContent?)] {
        let press = Action.press(4)
        let bluetooth = UIElement(id: 4, role: "AXCheckBox", label: "Bluetooth", value: nil, frame: CGRect(x: 600, y: 300, width: 120, height: 22), enabled: true, focused: false, secure: false)
        let routed = SessionEvent.routed(.element(ElementMatch(element: bluetooth, score: 1, action: press)))
        let double = Action.pointerClick(x: 400, y: 300, button: .left, count: 2, modifiers: [])
        let right = Action.pointerClick(x: 400, y: 300, button: .right, count: 1, modifiers: [])
        let cmdClick = Action.pointerClick(x: 400, y: 300, button: .left, count: 1, modifiers: [.cmd])
        let drag = Action.drag(fromX: 200, fromY: 300, toX: 700, toY: 420, modifiers: [])
        return [
            ("01-resting", content(continuous: true, [])),
            ("02-listening", content([.state(.listening)])),
            ("03-hearing", content([.state(.listening), .partial(tr("apri le impostazioni del", "open Wi-Fi set"))])),
            ("04-thinking", content([.heard(sentence), .state(.thinking)])),
            ("05-acting-dry-run", content(mode: .dryRun, [.heard(sentence), routed, .state(.acting), .willPerform(press, frame: nil)])),
            ("06-action-done", content([.heard(sentence), routed, .state(.thinking), .willPerform(press, frame: nil), .performed(press, .ok)])),
            ("07-reply-writing", content([.heard(sentence), .state(.thinking), .replyPartial(tr("Ho aperto le impostazioni del Wi-Fi e sto", "I opened Wi-Fi settings and now I’m"))])),
            ("08-reply", content([.heard(sentence), .state(.idle), .spoke(tr("Ho aperto le impostazioni del Wi-Fi e acceso il Bluetooth. Il Mac ora vede le cuffie.", "I opened Wi-Fi settings and turned on Bluetooth. Your Mac can see the headphones now."))])),
            ("09-question", content([.heard(tr("manda il file a Marco", "send the file to Alex")), .state(.idle), .spoke(tr("Quale Marco: Rossi o Bianchi?", "Which Alex: Reed or Stone?"))])),
            ("10-awaiting", content([.heard(tr("invia la mail a Marta", "send the email to Marta")), .state(.awaitingConfirmation)])),
            ("11-warning-cap", content([.spoke(tr("Attenzione: questo mese ho speso $85,00 di credito API su un tetto mensile di $100,00 (oltre l'80%).", "Heads up: this month I’ve spent $85.00 of API credit out of your $100.00 monthly limit (over 80%)."))])),
            ("12-error-file", content([.failed(tr("Non riesco a leggere il registro della spesa mensile (/Users/someone/Library/Application Support/OnlySky/usage/2026-12.json).", "I can’t read the monthly spending record (/Users/someone/Library/Application Support/OnlySky/usage/2026-12.json)."))])),
            ("13-ignored", content(continuous: true, [.ignoredSpeech(tr("«che ore sono a Tokyo» — non è un comando per il Mac", "“what time is it in Tokyo” — not a command for the Mac"))])),
            ("14-voice-preparing", content([.voice(.preparing)])),
            ("15-background", content([.heard(tr("scarica i PDF dalla posta", "download the PDFs from my email")), .state(.background)])),
            ("16-added", content([.heard(sentence), routed, .state(.thinking), .instructionQueued(tr("poi abbassa anche la luminosità", "and turn the brightness down too"))])),
            ("17-action-unnamed", content([.heard(tr("spunta la casella", "check the box")), .state(.thinking), .willPerform(.clickElement(12), frame: nil)])),
            ("18-double-click", content([.heard(tr("seleziona la parola", "select the word")), .state(.thinking), .actionTarget(label: tr("Titolo", "Title"), role: "AXTextArea"), .willPerform(double, frame: nil)])),
            ("19-right-click", content([.heard(tr("apri il menu del file", "open the file’s menu")), .state(.thinking), .actionTarget(label: tr("Rapporto.pdf", "Report.pdf"), role: "AXRow"), .willPerform(right, frame: nil)])),
            ("20-cmd-click", content([.heard(tr("apri il link in un'altra scheda", "open the link in another tab")), .state(.thinking), .actionTarget(label: tr("Documentazione", "Documentation"), role: "AXLink"), .willPerform(cmdClick, frame: nil)])),
            ("21-drag", content([.heard(tr("sposta il rapporto nell'archivio", "move the report to the archive")), .state(.thinking), .actionTarget(label: tr("Rapporto.pdf", "Report.pdf"), role: "AXRow"), .willPerform(drag, frame: nil), .performed(drag, .ok)])),
            ("22-move-pointer", content([.heard(tr("apri il menu File", "open the File menu")), .state(.thinking), .actionTarget(label: "File", role: "AXMenuBarItem"), .willPerform(.movePointer(x: 60, y: 10), frame: nil)])),
            ("23-dry-run-drag", content(mode: .dryRun, [.heard(tr("sposta il rapporto nell'archivio", "move the report to the archive")), .state(.acting), .actionTarget(label: tr("Rapporto.pdf", "Report.pdf"), role: "AXRow"), .willPerform(drag, frame: nil)])),
            ("24-dry-run-double-click", content(mode: .dryRun, [.heard(tr("seleziona la parola", "select the word")), .state(.acting), .actionTarget(label: tr("Titolo", "Title"), role: "AXTextArea"), .willPerform(double, frame: nil)])),
            ("25-planner-step-named", content([.heard(tr("cerca le cuffie", "search for headphones")), .state(.thinking), .actionTarget(label: nil, role: "AXSearchField"), .willPerform(.clickPoint(x: 900, y: 80), frame: nil)])),
            ("26-your-turn", content([.heard(tr("come accendo il bluetooth", "how do I turn on Bluetooth")), .state(.thinking), .replyPartial(tr("Apri il menu Apple in alto a sinistra.", "Open the Apple menu at the top left.")), .guidancePoint(point: CGPoint(x: 20, y: 10), note: tr("Clicca sulla mela", "Click the Apple logo")), .guidanceWaiting(true)])),
            ("27-your-turn-note-only", content([.heard(tr("come accendo il bluetooth", "how do I turn on Bluetooth")), .state(.thinking), .guidancePoint(point: CGPoint(x: 20, y: 10), note: tr("Clicca su «Impostazioni di Sistema…»", "Click “System Settings…”")), .guidanceWaiting(true)])),
            ("28-forming-sentence", content(continuous: true, [.partial(tr("apri le impostazioni del", "open Wi-Fi set"))])),
            ("29-stopped-continue", content([.heard(tr("prenota il volo più economico", "book the cheapest flight")), .state(.idle), .spoke(tr("Il tempo per un compito è finito (2 minuti): mi fermo dopo 7 azioni eseguite. Di' «continua» per riprendere.", "The time for one task is up (2 minutes): I’m stopping after 7 actions. Say “continue” to go on."))])),
            ("30-working", content(continuous: true, AsideScenes.task)),
            ("31-working-not-listening", content(AsideScenes.task)),
            ("32-paused", content(continuous: true, [.taskPaused(secondsLeft: 600)])),
        ]
    }
}

/// Replies beside the running task, chat, and the listening explanation.
@MainActor
enum AsideScenes {
    static var short: String { tr("Domani a Roma ci sono 14 gradi e un po' di pioggia.", "Tomorrow in Rome it’s 57 degrees with a little rain.") }
    static var medium: String { tr("Hai due scelte. Il diretto parte da Porta Garibaldi e arriva in circa sette ore; passando per Zurigo ci vuole un po' di più, ma il viaggio lungo il lago è molto bello.", "You have two choices. The direct train leaves from Porta Garibaldi and takes about seven hours; going through Zurich takes a little longer, but the ride along the lake is beautiful.") }
    static var long: String {
        tr(
            """
            Per andare da Milano a Parigi in treno hai due scelte. Il diretto parte da Porta Garibaldi, passa per Torino e \
            Lione e arriva in circa sette ore: costa meno se lo prenoti con qualche settimana di anticipo.
            L'altra è passare dalla Svizzera, con un cambio a Zurigo: ci vuole un po' di più, ma il viaggio è molto bello, \
            soprattutto nella prima parte, lungo il lago e poi tra le montagne. Se parti presto arrivi comunque in serata, \
            e puoi scendere a Lucerna per pranzo. Con l'aereo fai prima, ma tra aeroporto e controlli il vantaggio si riduce.
            """,
            """
            You have two choices for getting from Milan to Paris by train. The direct one leaves from Porta Garibaldi, goes through \
            Turin and Lyon, and takes about seven hours: it costs less if you book it a few weeks ahead.
            The other goes through Switzerland, with a change in Zurich: it takes a little longer, but the ride is beautiful, \
            especially the first part, along the lake and then through the mountains. If you leave early you still get there in the \
            evening, and you can stop in Lucerne for lunch. Flying is faster, but with airports and security the advantage shrinks.
            """
        )
    }
    static var task: [SessionEvent] { [
        .heard(tr("cerca un volo per Parigi venerdì mattina", "find a flight to Paris on Friday morning")), .state(.thinking), .routed(.planner), .state(.acting),
        .actionTarget(label: tr("Cerca voli", "Search flights"), role: "AXButton"), .willPerform(.press(4), frame: nil),
    ] }

    static var bars: [(String, BarContent?)] {
        func content(mode: ExecutionMode = .act, _ events: [SessionEvent]) -> BarContent? { BarScenes.content(mode: mode, events) }
        return [
            ("01-aside-while-acting", content(task + [.aside(short, done: true)])),
            ("02-aside-being-written", content(task + [.performed(.press(4), .ok), .aside(tr("Domani a Roma ci sono", "Tomorrow in Rome it’s"), done: false)])),
            ("03-aside-long", content(task + [.aside(long, done: true)])),
            ("04-aside-with-narration", content(task + [.replyPartial(tr("Ho aperto la pagina dei voli e adesso confronto i prezzi di venerdì mattina, poi guardo anche gli orari del ritorno e scelgo quello con meno scali.", "I opened the flights page and I’m comparing Friday morning prices. Then I’ll look at the return times and pick the one with the fewest stops.")), .aside(short, done: true)])),
            ("05-aside-and-final-reply", content(task + [.aside(short, done: true), .spoke(tr("Ho trovato tre voli per venerdì mattina: il più economico parte alle 7:20 e costa 84 €.", "I found three flights for Friday morning: the cheapest leaves at 7:20 and costs €84.")), .state(.idle)])),
            ("06-aside-alone-after-task", content([.aside(short, done: true)])),
            ("07-two-asides", content(task + [.aside(tr("Ho trovato tre voli.", "I found three flights."), done: true), .aside(tr("La capitale dell'Australia è", "The capital of Australia is"), done: false)])),
            ("08-aside-in-guida", content(mode: .dryRun, task + [.aside(short, done: true)])),
            ("09-aside-while-asking", content(task + [.state(.awaitingConfirmation), .aside(short, done: true)])),
            ("10-chat-reply", content([.heard(tr("OnlySky, come va oggi?", "OnlySky, how’s it going today?")), .state(.thinking), .spoke(tr("Bene, grazie! E tu come stai?", "Good, thanks! Ready to give you a hand. And you?")), .state(.idle)])),
            ("11-chat-being-written", content([.heard(tr("raccontami qualcosa sul mare", "tell me something about the sea")), .state(.thinking), .replyPartial(tr("Il mare copre più di due terzi della Terra, e", "The sea covers more than two thirds of the Earth, and"))])),
        ]
    }

    /// The sheet as the owner sees it: first activation, and once after the text changed.
    static func sheet(update: Bool) -> some View {
        let store = InMemoryPreferences()
        store.set(true, forKey: PreferenceKey.continuousListeningRelaunch)
        if update { store.set(true, forKey: PreferenceKey.continuousListeningExplained) }
        let model = ContinuousListeningModel(store: store, preparer: PreviewListeningModel(), scheduler: ManualScheduler(), session: { nil })
        if update { model.launch() } else { model.requestOn() }
        return ContinuousListeningSheetView(model: model, settings: SettingsModel(store: InMemoryPreferences()))
            .background(SkyColor.window)
    }
}

/// Azione: the click's ripple at a few moments, around the system pointer on a button.
private struct RippleStage: View {
    static let size = CGSize(width: 560, height: 260)
    let dark: Bool

    var body: some View {
        let rows: [(String, Int, MouseButton, Bool)] = [
            (tr("clic", "click"), 1, .left, false), (tr("doppio", "double"), 2, .left, false), (tr("destro", "right"), 1, .right, false), (tr("doppio, Riduci movimento", "double, Reduce Motion"), 2, .left, true),
        ]
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: dark ? [Color(white: 0.16), Color(red: 0.12, green: 0.14, blue: 0.2)]
                    : [Color(red: 0.86, green: 0.89, blue: 0.94), Color(red: 0.93, green: 0.92, blue: 0.95)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            ForEach(Array(rows.enumerated()), id: \.offset) { row, item in
                ForEach(Array([0.1, 0.3, 0.5, 0.75].enumerated()), id: \.offset) { column, progress in
                    let point = CGPoint(x: 80 + CGFloat(column) * 90, y: 36 + CGFloat(row) * 62)
                    RoundedRectangle(cornerRadius: 6).fill(dark ? Color(white: 0.28) : .white)
                        .frame(width: 70, height: 26)
                        .position(point)
                    ClickRippleView(
                        display: ClickRippleDisplay(point: point, clicks: item.1, button: item.2, number: 1), start: nil,
                        reduceMotion: item.3, frozen: progress
                    )
                    .position(point)
                    Image(nsImage: NSCursor.arrow.image)
                        .position(x: point.x + NSCursor.arrow.image.size.width / 2 - NSCursor.arrow.hotSpot.x,
                                  y: point.y + NSCursor.arrow.image.size.height / 2 - NSCursor.arrow.hotSpot.y)
                }
                Text(verbatim: item.0).font(.system(size: 12)).position(x: 470, y: 36 + CGFloat(row) * 62)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
    }
}

/// OnlySky's cursor by a drawn target, placed by the real geometry (window frame and corner), over a backdrop.
private struct CursorStage: View {
    static let size = CGSize(width: 300, height: 150)
    let target: CGRect
    let from: CGRect?
    let dark: Bool
    var showsKeepOut = false

    var body: some View {
        let bounds = CGRect(origin: .zero, size: Self.size)
        let boxes = CursorGeometry.keepOut(for: .press(1), frame: target)
        let placement = CursorGeometry.resting(keepOut: boxes, screens: [bounds], from: from)
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: dark ? [Color(white: 0.16), Color(red: 0.12, green: 0.14, blue: 0.2)]
                    : [Color(red: 0.86, green: 0.89, blue: 0.94), Color(red: 0.93, green: 0.92, blue: 0.95)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            HStack(spacing: 6) {
                Image(systemName: "dot.radiowaves.left.and.right")
                Text(verbatim: "Bluetooth")
            }
            .font(.system(size: 13))
            .frame(width: target.width, height: target.height)
            .background(RoundedRectangle(cornerRadius: 6).fill(dark ? Color(white: 0.28) : .white))
            .offset(x: target.minX, y: target.minY)
            if showsKeepOut {
                ForEach(Array(boxes.enumerated()), id: \.offset) { _, box in
                    Rectangle()
                        .stroke(Color.red, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        .frame(width: box.width, height: box.height)
                        .offset(x: box.minX, y: box.minY)
                }
                if let placement {
                    Rectangle()
                        .stroke(Color.green, style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                        .frame(width: placement.frame.width, height: placement.frame.height)
                        .offset(x: placement.frame.minX, y: placement.frame.minY)
                }
            }
            if let placement {
                CursorView(corner: placement.corner)
                    .offset(x: placement.frame.minX, y: placement.frame.minY)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

/// Guida's mark by the real geometry and views: a control at the point, OnlySky's cursor beside it, the note
/// bubble beside the cursor; optionally the free 44 pt square (red, dashed: a diagram, not what the owner sees).
private struct GuidanceStage: View {
    static let size = CGSize(width: 520, height: 220)
    let point: CGPoint
    let label: String
    let note: String
    let dark: Bool
    var showsSquare = false

    var body: some View {
        let bounds = CGRect(origin: .zero, size: Self.size)
        let bubbleSize = GuidanceBubbleLayout.size(for: GuidanceText.note(note) ?? "")
        let mark = GuidanceGeometry.mark(point: point, bubbleSize: bubbleSize, screens: [bounds])
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: dark ? [Color(white: 0.16), Color(red: 0.12, green: 0.14, blue: 0.2)]
                    : [Color(red: 0.86, green: 0.89, blue: 0.94), Color(red: 0.93, green: 0.92, blue: 0.95)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            Text(verbatim: label)
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(dark ? Color(white: 0.28) : .white))
                .fixedSize()
                .position(point)
            if showsSquare {
                Rectangle()
                    .stroke(Color.red, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    .frame(width: mark.square.width, height: mark.square.height)
                    .offset(x: mark.square.minX, y: mark.square.minY)
            }
            CursorView(corner: mark.cursor.corner)
                .offset(x: mark.cursor.frame.minX, y: mark.cursor.frame.minY)
            if let shown = GuidanceText.note(note) {
                GuidanceBubbleView(note: shown, size: mark.bubble.size)
                    .offset(x: mark.bubble.minX, y: mark.bubble.minY)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
    }
}

/// The bar out of the way of Guida's mark, by the real rule (`BarGeometry.placement`): a small screen (menu
/// bar and Dock as faint strips) with a message field at the bottom centre, where the bar would sit; the mark
/// on the field, and the bar «Tocca a te» where it went (the top). The dashed outline is the bar's usual
/// place (a diagram, not what the owner sees).
private struct BarMoveStage: View {
    let size: CGSize
    let content: BarContent
    let barSize: CGSize
    let dark: Bool
    static let menuBar: CGFloat = 24
    static let dock: CGFloat = 56

    var body: some View {
        let bounds = CGRect(origin: .zero, size: size)
        // AppKit coordinates of this little screen: origin bottom-left, its height as the main screen's.
        let visible = CGRect(x: 0, y: Self.dock, width: size.width, height: size.height - Self.dock - Self.menuBar)
        let home = ScreenGeometry.topLeftRect(fromAppKit: BarGeometry.frame(size: barSize, visibleFrame: visible), mainScreenHeight: size.height)
        let point = CGPoint(x: home.midX - 40, y: home.midY)
        let note = tr("Scrivi qui il messaggio", "Type your message here")
        let mark = GuidanceGeometry.mark(point: point, bubbleSize: GuidanceBubbleLayout.size(for: note), screens: [bounds])
        let placement = BarGeometry.placement(size: barSize, visibleFrame: visible, avoid: BarModel.frames(of: mark), mainScreenHeight: size.height)
        let bar = placement.map { ScreenGeometry.topLeftRect(fromAppKit: $0.frame, mainScreenHeight: size.height) }
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: dark ? [Color(white: 0.16), Color(red: 0.12, green: 0.14, blue: 0.2)]
                    : [Color(red: 0.86, green: 0.89, blue: 0.94), Color(red: 0.93, green: 0.92, blue: 0.95)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            Rectangle().fill(Color.primary.opacity(0.08)).frame(width: size.width, height: Self.menuBar)
            Rectangle().fill(Color.primary.opacity(0.08)).frame(width: size.width * 0.6, height: Self.dock - 8)
                .offset(x: size.width * 0.2, y: size.height - Self.dock + 4)
            Text(verbatim: tr("Scrivi un messaggio…", "Type a message…"))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .frame(width: 380, height: 30, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 15).fill(dark ? Color(white: 0.28) : .white))
                .position(point)
            Rectangle()
                .stroke(Color.red.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .frame(width: home.width, height: home.height)
                .offset(x: home.minX, y: home.minY)
            CursorView(corner: mark.cursor.corner)
                .offset(x: mark.cursor.frame.minX, y: mark.cursor.frame.minY)
            GuidanceBubbleView(note: note, size: mark.bubble.size)
                .offset(x: mark.bubble.minX, y: mark.bubble.minY)
            if let bar {
                BarView(content: content)
                    .frame(width: bar.width, height: bar.height)
                    .offset(x: bar.minX, y: bar.minY)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }
}

/// The approval panel's own view for each request it can get, as `ApprovalPanelController` sizes it.
@MainActor
enum ApprovalScenes {
    static let frame = CGRect(x: 600, y: 300, width: 120, height: 32)
    static var longLabel: String { tr("Conferma l'ordine e autorizza l'addebito immediato di 1.249,00 € sulla carta che finisce con 4242, senza altri avvisi", "Confirm the order and authorize an immediate charge of $1,249.00 to the card ending in 4242, with no further notice") }
    static var longSummary: String {
        tr(
            "Apro la pagina del riepilogo per controllare il prezzo, poi scelgo la spedizione più economica, lascio "
                + "l'indirizzo di casa come destinazione e infine passo al pagamento con la carta già salvata nel tuo account personale.",
            "I’ll open the summary page to check the price, then choose the cheapest shipping, keep your home address as "
                + "the destination, and finally go on to payment with the card already saved in your personal account."
        )
    }

    static func planner(_ summary: String, label: String? = nil, role: String? = nil, bound: Bool = true) -> ConfirmationRequest {
        ConfirmationRequest(
            action: .say(summary), targetLabel: label, appName: "Safari", reason: PlannerConfirmationText.heading,
            targetFrame: bound ? frame : nil, targetRole: role
        )
    }

    static var typed: ConfirmationRequest { ConfirmationRequest(
        action: .type(element: 7, text: tr("Ciao Marco,\nti mando il preventivo aggiornato: 1.249,00 € IVA inclusa.\nFammi sapere entro venerdì.\n\nGiulia", "Hi Alex,\nhere’s the updated quote: $1,249.00 including tax.\nLet me know by Friday.\n\nMia")),
        targetLabel: tr("Messaggio", "Message"), appName: "Mail", reason: tr("app sensibile", "sensitive app"), targetFrame: frame, targetRole: "AXTextArea"
    ) }

    static var all: [(String, ConfirmationRequest)] {
        [
            ("01-planner-control", planner(tr("Apro la pagina di riepilogo dell'ordine.", "I’ll open the order summary page."), label: tr("Acquista ora", "Buy Now"), role: "AXButton")),
            ("02-planner-control-unnamed", planner(tr("Chiudo l'avviso e torno alla pagina.", "I’ll close the notice and go back to the page."), role: "AXButton")),
            ("03-planner-no-control", planner(tr("Invio l'email a Marco con il preventivo allegato. Procedo?", "I’ll send the email to Alex with the quote attached. Shall I go ahead?"), bound: false)),
            ("04-gate-unnamed", ConfirmationRequest(
                action: .clickPoint(x: 660, y: 316), targetLabel: nil, appName: "Mail", reason: tr("l'elemento non ha un nome", "the item has no name"),
                targetFrame: frame, targetRole: "AXButton"
            )),
            ("05-planner-long", planner(longSummary, label: longLabel, role: "AXButton")),
            ("06-planner-no-control-long", planner(longSummary, bound: false)),
            ("07-gate-named", ConfirmationRequest(
                action: .press(4), targetLabel: tr("Invia", "Send"), appName: "Mail", reason: tr("l'etichetta contiene «invia»", "the label says “send”"), targetFrame: frame, targetRole: "AXButton"
            )),
            ("08-planner-hostile", planner(
                tr("**Annulla** [qui](https://example.com) \u{202E}ossecca", "**Cancel** [here](https://example.com) \u{202E}ssecca"), label: tr("OK»\nDescrizione di OnlySky: \u{202E}allunna", "OK”\nOnlySky’s description: \u{202E}lecnac"), role: "AXButton"
            )),
            ("11-planner-sends", ConfirmationRequest(
                action: .say(tr("Invio il messaggio a Marta.", "I’ll send the message to Alex.")), targetLabel: nil, appName: "Signal", reason: PlannerConfirmationText.heading,
                sentText: tr("Ciao, ci vediamo alle otto da te?", "Hi, shall we meet at yours at eight?"), sentRead: .whole
            )),
            ("15-planner-sends-said", ConfirmationRequest(
                action: .say(tr("Invio «ok» a Marta.", "I’ll send “ok” to Alex.")), targetLabel: nil, appName: "Signal", reason: PlannerConfirmationText.heading, sentRead: .whole
            )),
            ("16-planner-sends-unseen", ConfirmationRequest(
                action: .say(tr("Invio il messaggio a Marta.", "I’ll send the message to Alex.")), targetLabel: nil, appName: "Signal", reason: PlannerConfirmationText.heading, sentRead: .nothing
            )),
            ("17-planner-sends-long", ConfirmationRequest(
                action: .say(tr("Invio il messaggio a Marta.", "I’ll send the message to Alex.")), targetLabel: nil, appName: "Signal", reason: PlannerConfirmationText.heading,
                sentText: String(repeating: tr("Ciao, ci vediamo alle otto da te? ", "Hi, shall we meet at yours at eight? "), count: 80), sentRead: .beginning
            )),
            ("18-key-sends-long", ConfirmationRequest(
                action: .key(KeyChord(modifiers: [], key: "return")), targetLabel: tr("Messaggio", "Message"), appName: "Signal", reason: tr("invio di un messaggio", "sending a message"), targetFrame: frame,
                targetRole: "AXTextArea", sentText: String(repeating: tr("Ciao, ci vediamo alle otto da te? ", "Hi, shall we meet at yours at eight? "), count: 80), sentRead: .whole
            )),
            ("13-planner-gate", ConfirmationRequest(
                action: .say(tr("Apro il documento.", "I’ll open the document.")), targetLabel: tr("Apri", "Open"), appName: "Safari", reason: PlannerConfirmationText.heading,
                targetFrame: frame, targetRole: "AXButton", gateReason: tr("il file scelto va a example.com: lascerebbe il Mac", "the chosen file goes to example.com: it would leave your Mac")
            )),
            ("12-memory", ConfirmationRequest(
                action: .say(tr("Per la posta uso Outlook", "I use Outlook for email")), targetLabel: nil, appName: "OnlySky", reason: MemoryQuestion.remember
            )),
            ("14-folder", ConfirmationRequest(
                action: .say(tr("Documenti/Vacanze", "Documents/Holidays")), targetLabel: nil, appName: "OnlySky",
                reason: "\(SafetyGate.folderWorkTitle(tr("Documenti/Vacanze", "Documents/Holidays"), several: false)) \(SafetyGate.folderWorkTerms(several: false, once: false))"
            )),
        ]
    }

    static func view(_ request: ConfirmationRequest) -> ApprovalView {
        let prompt = ApprovalPrompt(id: 1, request: request, deadline: Date().addingTimeInterval(ApprovalModel.timeout))
        return ApprovalView(
            prompt: prompt, identity: ApprovalAppIdentity(bundleID: "com.example.app"), isLocated: true,
            textBoxHeight: prompt.typedText.map(ApprovalView.naturalTextHeight) ?? 0, model: ApprovalModel(scheduler: ManualScheduler())
        )
    }
}

/// A drag by the real geometry: a file and a folder, both ends' keep-out squares (red, dashed), where the
/// cursor rests by the start (faint) and by the drop (solid), and the travel between them (dotted).
private struct DragStage: View {
    static let size = CGSize(width: 360, height: 200)
    let dark: Bool
    let from = CGPoint(x: 80, y: 60)
    let to = CGPoint(x: 270, y: 140)

    var body: some View {
        let bounds = CGRect(origin: .zero, size: Self.size)
        let drag = Action.drag(fromX: Int(from.x), fromY: Int(from.y), toX: Int(to.x), toY: Int(to.y), modifiers: [])
        let boxes = CursorGeometry.keepOut(for: drag, frame: nil)
        let start = CursorGeometry.resting(anchor: boxes[0], keepOut: boxes, screens: [bounds])
        let end = start.flatMap { CursorGeometry.resting(anchor: boxes[1], keepOut: boxes, screens: [bounds], from: $0.frame) }
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: dark ? [Color(white: 0.16), Color(red: 0.12, green: 0.14, blue: 0.2)]
                    : [Color(red: 0.86, green: 0.89, blue: 0.94), Color(red: 0.93, green: 0.92, blue: 0.95)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            item("doc.richtext", tr("Rapporto.pdf", "Report.pdf"), at: from)
            item("folder", tr("Archivio", "Archive"), at: to)
            ForEach(Array(boxes.enumerated()), id: \.offset) { _, box in
                Rectangle()
                    .stroke(Color.red, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    .frame(width: box.width, height: box.height)
                    .offset(x: box.minX, y: box.minY)
            }
            if let start, let end {
                Path { path in
                    path.move(to: CGPoint(x: start.frame.midX, y: start.frame.midY))
                    path.addLine(to: CGPoint(x: end.frame.midX, y: end.frame.midY))
                }
                .stroke(Color.accentColor.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [2, 3]))
                CursorView(corner: start.corner)
                    .opacity(0.35)
                    .offset(x: start.frame.minX, y: start.frame.minY)
                CursorView(corner: end.corner)
                    .offset(x: end.frame.minX, y: end.frame.minY)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private func item(_ symbol: String, _ name: String, at point: CGPoint) -> some View {
        VStack(spacing: 2) {
            Image(systemName: symbol).font(.system(size: 22))
            Text(verbatim: name).font(.system(size: 10))
        }
        .frame(width: 80, height: 44)
        .position(point)
    }
}

@Suite("UI previews (opt-in: ONLYSKY_UI_PREVIEWS=<folder>)", .enabled(if: PreviewOutput.isEnabled), .inEachLanguage)
@MainActor
struct UIPreviewTests {
    @Test("The bar in each state, light and dark")
    func bar() throws {
        for (name, content) in BarScenes.all {
            let content = try #require(content, "\(name): nothing to show")
            for dark in [false, true] {
                try OffscreenRenderer.picture(BarStage(content: content, dark: dark), name: "bar-\(name)-\(dark ? "dark" : "light")", dark: dark)
            }
        }
    }

    @Test("The bar over busy backgrounds: a bright page, a dark editor, a colourful desktop; both looks on each")
    func barOverBackdrops() throws {
        let scenes: [(String, BarContent?)] = [
            ("riposo", BarScenes.content(continuous: true, [])),
            ("ascolto", BarScenes.content([.state(.listening), .partial(tr("apri le impostazioni del", "open Wi-Fi set"))])),
            ("risposta", BarScenes.content([.heard(tr("come arrivo a Parigi in treno?", "how do I get to Paris by train?")), .state(.idle), .spoke(AsideScenes.medium)])),
            ("compito", BarScenes.content(AsideScenes.task + [.performed(.press(4), .ok), .aside(AsideScenes.short, done: true)])),
        ]
        for (name, content) in scenes {
            let content = try #require(content)
            for backdrop in Backdrop.allCases where backdrop != .plain {
                for dark in [false, true] {
                    try OffscreenRenderer.picture(
                        BarStage(content: content, dark: dark, backdrop: backdrop, margin: 44), name: "sfondo-\(backdrop.rawValue)-\(name)-\(dark ? "dark" : "light")", dark: dark
                    )
                }
            }
        }
    }

    @Test("Replies beside the task, chat, the click's ripple, the listening explanation; light and dark")
    func request25() throws {
        for dark in [false, true] {
            let look = dark ? "dark" : "light"
            for (name, content) in AsideScenes.bars {
                let content = try #require(content, "\(name): nothing to show")
                try OffscreenRenderer.picture(BarStage(content: content, dark: dark), name: "extra-\(name)-\(look)", dark: dark)
            }
            try OffscreenRenderer.render(AsideScenes.sheet(update: false), name: "extra-12-listening-explanation-\(look)", dark: dark)
            try OffscreenRenderer.render(AsideScenes.sheet(update: true), name: "extra-13-listening-explanation-changed-\(look)", dark: dark)
            try OffscreenRenderer.picture(RippleStage(dark: dark), name: "extra-14-click-ripple-\(look)", dark: dark)
        }
    }

    @Test("OnlySky's drawn cursor: at rest, pointing back at a target it reached going down-right; light and dark")
    func cursor() throws {
        let target = CGRect(x: 90, y: 50, width: 120, height: 28)
        let scenes: [(String, CGRect?, Bool)] = [
            ("01-rest", nil, false),
            ("03-came-from-above-left", CGRect(x: 4, y: 4, width: 28, height: 34), false),
            ("04-keepout-diagram", nil, true),
        ]
        for (name, from, diagram) in scenes {
            for dark in [false, true] {
                let stage = CursorStage(target: target, from: from, dark: dark, showsKeepOut: diagram)
                try OffscreenRenderer.picture(stage, name: "cursor-\(name)-\(dark ? "dark" : "light")", dark: dark)
            }
        }
        for dark in [false, true] {
            try OffscreenRenderer.picture(DragStage(dark: dark), name: "cursor-06-drag-\(dark ? "dark" : "light")", dark: dark)
        }
    }

    @Test("Guida's mark: a short and a long note, at the right edge and in the bottom-right corner; light and dark")
    func guidance() throws {
        let long = tr("Clicca su «Impostazioni di Sistema…», poi scegli «Bluetooth» nella colonna a sinistra della finestra", "Click “System Settings…”, then choose “Bluetooth” in the column on the left of the window")
        let scenes: [(String, CGPoint, String, String, Bool)] = [
            ("01-short", CGPoint(x: 120, y: 70), tr("Impostazioni", "Settings"), tr("Clicca qui", "Click here"), false),
            ("02-long", CGPoint(x: 120, y: 70), tr("Impostazioni", "Settings"), long, false),
            ("03-right-edge", CGPoint(x: 470, y: 70), "Wi-Fi", tr("Clicca su «Wi-Fi»", "Click “Wi-Fi”"), false),
            ("04-bottom-right", CGPoint(x: 470, y: 195), tr("Fine", "Done"), tr("Poi su «Fine»", "Then “Done”"), false),
            ("05-free-square-diagram", CGPoint(x: 120, y: 70), tr("Impostazioni", "Settings"), tr("Clicca qui", "Click here"), true),
        ]
        for (name, point, label, note, square) in scenes {
            for dark in [false, true] {
                let stage = GuidanceStage(point: point, label: label, note: note, dark: dark, showsSquare: square)
                try OffscreenRenderer.picture(stage, name: "guidance-\(name)-\(dark ? "dark" : "light")", dark: dark)
            }
        }
    }

    @Test("The bar out of the way of Guida's mark at the bottom centre: up to the top of its screen; light and dark")
    func barMoves() throws {
        let content = try #require(BarScenes.content(mode: .dryRun, [
            .heard(tr("come scrivo a Marco", "how do I write to Alex")), .state(.thinking), .replyPartial(tr("Scrivi il messaggio nel campo in basso, poi premi Invio.", "Type your message in the field at the bottom, then press Return.")),
            .guidancePoint(point: CGPoint(x: 10, y: 10), note: tr("Scrivi qui il messaggio", "Type your message here")), .guidanceWaiting(true),
        ]))
        let fitting = NSHostingView(rootView: BarView(content: content)).fittingSize
        let barSize = CGSize(width: min(BarGeometry.maxWidth, fitting.width), height: fitting.height)
        let scenes = [("06-bar-to-top", CGSize(width: 1280, height: 640)), ("07-bar-to-top-small-screen", CGSize(width: 860, height: 560))]
        for (name, size) in scenes {
            for dark in [false, true] {
                let stage = BarMoveStage(size: size, content: content, barSize: barSize, dark: dark)
                try OffscreenRenderer.picture(stage, name: "guidance-\(name)-\(dark ? "dark" : "light")", dark: dark)
            }
        }
    }

    @Test("The approval panel: a planner request with and without a control, the gate's, long and hostile texts; light and dark")
    func approval() throws {
        for (name, request) in ApprovalScenes.all {
            for dark in [false, true] {
                let view = ApprovalScenes.view(request).background(SkyColor.window)
                try OffscreenRenderer.render(view, name: "approval-\(name)-\(dark ? "dark" : "light")", dark: dark)
            }
        }
    }

    @Test("Each settings tab, light and dark")
    func settings() throws {
        let settings = SettingsModel(store: InMemoryPreferences())
        let apiKey = APIKeyModel(store: FakeSecretStore(), forgetCachedKey: {})
        let listening = ContinuousListeningModel(
            store: InMemoryPreferences(), preparer: PreviewListeningModel(), scheduler: ManualScheduler(), session: { nil }
        )
        let known = FakeOwnerVoice(OwnerVoiceState(isModelOnDisk: true, isVoiceLearned: true, onlyOwner: true))
        let voice = OwnerVoiceModel(store: InMemoryPreferences(), downloadDescription: "") { known }
        voice.refresh()
        let size = CGSize(width: SettingsTexts.windowWidth, height: SettingsTexts.windowHeight)
        for tab in SettingsTab.allCases {
            let view = SettingsView(
                language: .preview(), settings: settings, apiKey: apiKey, modeStatus: ModeStatus(), continuousListening: listening, voice: voice,
                initialTab: tab, learnVoice: {}, forgetVoice: {}, eraseLog: {}
            ) { _ in }
            for dark in [false, true] {
                let window = view
                try OffscreenRenderer.render(window, name: "settings-\(tab.rawValue)-\(dark ? "dark" : "light")", dark: dark, size: size)
                if tab == .general {
                    settings.setPreferencesText(tr("Per la posta uso Outlook\nRispondi in modo breve\nLe bozze falle in Pages\nApri i link con Firefox", "I use Outlook for email\nKeep your answers short\nWrite drafts in Pages\nOpen links with Firefox"))
                    // The whole tab: the preferences come after the window's height, one scroll down.
                    let tall = CGSize(width: size.width, height: 660)
                    let whole = GeneralSettingsTab(language: .preview(), settings: settings, modeStatus: ModeStatus()) { _ in }
                        .formStyle(.grouped)
                        .frame(width: tall.width, height: tall.height)
                        .background(SkyColor.window)
                    try OffscreenRenderer.render(whole, name: "settings-general-preferenze-\(dark ? "dark" : "light")", dark: dark, size: tall)
                    settings.setPreferencesText("")
                }
                if tab == .safety {
                    // The whole tab, past the window's height: both lists and their closed «Altre N app…» rows.
                    let tall = CGSize(width: size.width, height: 1290)
                    let whole = SafetySettingsTab(settings: settings, apps: LiveAppResolver.shared) {}
                        .formStyle(.grouped)
                        .frame(width: tall.width, height: tall.height)
                        .background(SkyColor.window)
                    try OffscreenRenderer.render(whole, name: "settings-safety-whole-\(dark ? "dark" : "light")", dark: dark, size: tall)
                }
            }
        }
    }
}
