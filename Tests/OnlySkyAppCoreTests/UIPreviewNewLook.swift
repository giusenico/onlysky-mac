// Test-only previews of the new look (opt-in like `UIPreviewRenderer`, never shipped): the moments of the bar's movements,
// the accessibility looks, the menu-bar icon and the menu's rows, the first window, the ring, the panel with a typed
// text; and the owner's before/after sheet, which also needs the folder of the old pictures:
//     ONLYSKY_UI_PREVIEWS=<folder> ONLYSKY_UI_BEFORE=<old pictures> swift test --filter UIPreview
import AppKit
import Foundation
import OnlySkyContract
import OnlySkyKit
import OnlySkyPlatform
import SwiftUI
import Testing
@testable import OnlySkyAppCore

/// Rows of the same thing at different moments, each with its time.
private struct MomentsStage<Row: View>: View {
    let title: String
    let moments: [String]
    let dark: Bool
    let row: (Int) -> Row

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(verbatim: title).font(.system(size: 13, weight: .semibold))
            ForEach(moments.indices, id: \.self) { index in
                HStack(spacing: 20) {
                    Text(verbatim: moments[index]).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary).frame(width: 62, alignment: .trailing)
                    row(index)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(26)
        .frame(width: 700, alignment: .leading)
        .background { PlainBackdrop(dark: dark) }
    }
}

/// The bar in a window of `size`, on its way from one size to another.
private struct GlidingBar: View {
    let content: BarContent
    let size: CGSize

    var body: some View {
        BarView(content: content, fillsWindow: true)
            .frame(width: size.width, height: size.height)
            .background { RoundedRectangle(cornerRadius: SkyRadius.slab).fill(.black).blur(radius: 13).opacity(0.22).offset(y: 6) }
    }
}

/// The menu as macOS lays it out, more or less: the system draws the real one, only the icon and the two rows with views
/// are OnlySky's drawing.
private struct MenuStage: View {
    let dark: Bool

    private struct Item: Identifiable {
        let id: String
        let symbol: String
        var detail: String?
        var mark: String?
        var key: String?
        var dimmed = false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Spacer()
                Image(systemName: "wifi")
                Image(nsImage: StatusIcon.image(state: .idle, continuousListening: true)).renderingMode(.template)
                Text(verbatim: tr("gio 12 mar  10:24", "Thu Mar 12  10:24 AM")).font(.system(size: 13, weight: .medium))
            }
            .padding(.horizontal, 14)
            .frame(width: 420, height: 30)
            .background(.primary.opacity(0.07))
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(nsImage: StatusIcon.image(state: .idle, continuousListening: true)).renderingMode(.template)
                    Text(verbatim: StatusMenuLines.state(.idle, mode: .dryRun, continuousListening: true))
                }
                .font(.system(size: 13)).foregroundStyle(.secondary).padding(.horizontal, 14).frame(height: 26)
                Hosted(view: CommandFieldView(model: CommandFieldModel(scheduler: ManualScheduler(), ownPID: 1))).frame(width: 340, height: 54)
                items([
                    Item(id: StatusMenuLabels.continuousListening, symbol: "waveform", detail: StatusMenuLabels.continuousListeningShortcut(.default), mark: "checkmark"),
                    Item(id: StatusMenuLabels.stop, symbol: "stop.circle", detail: StatusMenuLabels.stopHint),
                    Item(id: StatusMenuLabels.lastReply, symbol: "text.bubble"),
                ])
                line
                items([
                    Item(id: ModeTexts.menuTitle(.dryRun), symbol: "hand.point.up.left", mark: "checkmark"),
                    Item(id: ModeTexts.menuTitle(.act), symbol: "cursorarrow.click"),
                ])
                line
                Text(verbatim: SpendPresentation.sectionTitle).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 20)
                spend
                line
                items([
                    Item(id: StatusMenuLabels.settings, symbol: "gearshape", key: "⌘,"), Item(id: StatusMenuLabels.more, symbol: "ellipsis.circle", key: "›"),
                    Item(id: StatusMenuLabels.quit, symbol: "power", key: "⌘Q"),
                ])
            }
            .padding(.vertical, 6)
            .frame(width: 352)
            .background(dark ? Color(white: 0.17) : Color(white: 0.97), in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))
            .padding(.leading, 40)
        }
        .padding(.bottom, 24)
        .frame(width: 420)
        .background { PlainBackdrop(dark: dark) }
    }

    private var line: some View { Divider().padding(.horizontal, 14).padding(.vertical, 5) }

    private var spend: some View {
        let view = SpendMenuView()
        view.show(SpendPresentation(MonthlySpend(month: "2026-12", spentUSD: 12.3, capUSD: 100, unreadable: nil)))
        return Hosted(view: view).frame(width: 340, height: view.frame.height)
    }

    private func items(_ items: [Item]) -> some View {
        ForEach(items) { item in
            HStack(spacing: 7) {
                Image(systemName: item.mark ?? "checkmark").font(.system(size: 10, weight: .semibold)).opacity(item.mark == nil ? 0 : 1)
                Image(systemName: item.symbol).frame(width: 18)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: item.id).lineLimit(1)
                    if let detail = item.detail { Text(verbatim: detail).font(.system(size: 11)).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
                if let key = item.key { Text(verbatim: key).foregroundStyle(.secondary) }
            }
            .font(.system(size: 13))
            .padding(.leading, 6).padding(.trailing, 14)
            .frame(height: item.detail == nil ? 24 : 38)
        }
    }

    private struct Hosted: NSViewRepresentable {
        let view: NSView
        func makeNSView(context: Context) -> NSView { view }
        func updateNSView(_ view: NSView, context: Context) {}
    }
}

/// The menu-bar icon in each state, large and at its real size.
private struct IconStage: View {
    let dark: Bool

    var body: some View {
        let states: [(SessionState, Bool, String)] = [
            (.idle, false, tr("pronto", "ready")), (.idle, true, tr("in ascolto", "listening")), (.listening, false, tr("ascolto", "hearing")), (.thinking, false, tr("penso", "thinking")), (.acting, false, tr("agisco", "acting")),
            (.awaitingConfirmation, false, tr("attesa conferma", "waiting")), (.background, false, tr("in background", "background")),
        ]
        HStack(spacing: 0) {
            ForEach(Array(states.enumerated()), id: \.offset) { _, item in
                let icon = Image(nsImage: StatusIcon.image(state: item.0, continuousListening: item.1)).renderingMode(.template)
                VStack(spacing: 12) {
                    icon
                    icon.resizable().frame(width: StatusIcon.size.width * 3, height: StatusIcon.size.height * 3)
                    Text(verbatim: item.2).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .frame(width: 104)
            }
        }
        .padding(.vertical, 18)
        .background { PlainBackdrop(dark: dark) }
    }
}

/// The confirmation's ring round a drawn button, by the real strips.
private struct RingStage: View {
    let dark: Bool

    private struct Strip: NSViewRepresentable {
        final class Dashes: NSView {
            override func draw(_ dirtyRect: NSRect) { RingDashes.draw(in: bounds) }
        }

        func makeNSView(context: Context) -> Dashes { Dashes() }
        func updateNSView(_ view: Dashes, context: Context) {}
    }

    var body: some View {
        let screen = CGRect(x: 0, y: 0, width: 320, height: 130)
        let target = CGRect(x: 96, y: 48, width: 128, height: 32)
        let strips = OverlayGeometry.ringStrips(around: target, thickness: RingDisplay.thickness(.awaitingConfirmation), gap: RingDisplay.gap)
        ZStack(alignment: .topLeading) {
            PlainBackdrop(dark: dark)
            Text(verbatim: tr("Acquista ora", "Buy Now")).font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                .frame(width: target.width, height: target.height)
                .background(Color.blue, in: RoundedRectangle(cornerRadius: 7))
                .offset(x: target.minX, y: target.minY)
            ForEach(Array(strips.enumerated()), id: \.offset) { _, strip in
                Strip().frame(width: strip.width, height: strip.height).offset(x: strip.minX, y: strip.minY)
            }
        }
        .frame(width: screen.width, height: screen.height)
    }
}

/// The owner's sheet: before and after, side by side.
private struct SummarySheet: View {
    struct Row {
        let label: String
        var note: String?
        let before: NSImage
        let after: NSImage
    }

    let rows: [Row]
    static let column: CGFloat = 424

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack(spacing: 14) {
                SkyOrb(mark: .resting, size: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: "OnlySky, prima e dopo").font(SkyType.hero).foregroundStyle(SkyColor.text)
                    Text(verbatim: "Disegnati dalle viste dell'app, fuori dallo schermo: sfocatura e ombre vere si vedono solo dal vivo.")
                        .font(SkyType.body).foregroundStyle(SkyColor.secondary)
                }
            }
            HStack(spacing: 0) {
                Color.clear.frame(width: 104, height: 1)
                Text(verbatim: "Prima").frame(width: Self.column)
                Text(verbatim: "Dopo").frame(width: Self.column)
            }
            .font(SkyType.title)
            .foregroundStyle(SkyColor.text)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: row.label).font(SkyType.heading).foregroundStyle(SkyColor.text)
                        if let note = row.note { Text(verbatim: note).font(SkyType.caption).foregroundStyle(SkyColor.secondary) }
                    }
                    .padding(.trailing, 10)
                    .frame(width: 104, alignment: .leading)
                    picture(row.before)
                    picture(row.after)
                }
            }
        }
        .padding(24)
        .background(SkyColor.window)
    }

    private func picture(_ image: NSImage) -> some View {
        let width = min(Self.column - 16, image.size.width)
        return Image(nsImage: image).resizable().interpolation(.high)
            .frame(width: width, height: (image.size.height * width / image.size.width).rounded())
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(SkyColor.text.opacity(0.1), lineWidth: 0.5))
            .frame(width: Self.column)
    }
}

@MainActor
private final class SilentPresenter: ApprovalPresenting {
    func present(_ prompt: ApprovalPrompt) {}
    func dismiss() {}
}

@Suite("UI previews of the new look (opt-in)", .enabled(if: PreviewOutput.isEnabled), .inEachLanguage)
@MainActor
struct UIPreviewNewLookTests {
    @Test("Moments of the bar's movements: opening from rest, thinking, a reply forming, a slab growing")
    func moments() throws {
        let resting = try #require(BarScenes.content(continuous: true, []))
        let listening = try #require(BarScenes.content(continuous: true, [.partial(tr("apri le impostazioni del", "open Wi-Fi set"))]))
        let thinking = try #require(BarScenes.content([.heard(BarScenes.sentence), .state(.thinking)]))
        let reply = try #require(BarScenes.content([.heard(tr("che tempo fa domani?", "what’s the weather tomorrow?")), .state(.idle), .spoke(AsideScenes.short)]))
        func size(_ content: BarContent) -> CGSize { NSHostingView(rootView: BarView(content: content)).fittingSize }
        func frame(_ size: CGSize) -> CGRect { CGRect(x: -size.width / 2, y: 0, width: size.width, height: size.height) }
        let opening = BarGlide(from: frame(size(resting)), to: frame(size(listening)))
        let growing = BarGlide(from: frame(size(listening)), to: frame(size(thinking)))
        for dark in [false, true] {
            let look = dark ? "dark" : "light"
            let times = [0, 0.05, 0.12, SkyMotion.glide]
            try OffscreenRenderer.picture(MomentsStage(title: tr("Da riposo ad ascolto (0,32 s)", "From rest to listening (0.32 s)"), moments: [tr("riposo", "rest")] + times.dropFirst().map(Self.milliseconds), dark: dark) { index in
                index == 0 ? AnyView(BarOnStage(content: resting)) : AnyView(GlidingBar(content: listening, size: opening.frame(at: times[index]).size))
            }, name: "movimento-1-riposo-ascolto-\(look)", dark: dark)
            try OffscreenRenderer.picture(MomentsStage(title: tr("Mentre pensa: le nuvole passano (un giro in 4,2 s)", "While it thinks: the clouds go by (one turn in 4.2 s)"), moments: ["0,3 s", "1,4 s", "2,3 s", "3,4 s"], dark: dark) { index in
                BarOnStage(content: thinking, moment: BarMoment(time: [0.3, 1.4, 2.3, 3.4][index]))
            }, name: "movimento-2-pensa-\(look)", dark: dark)
            try OffscreenRenderer.picture(MomentsStage(title: tr("La risposta si forma (al massimo 0,55 s)", "The reply forms (0.55 s at most)"), moments: ["60 ms", "180 ms", "350 ms", "550 ms"], dark: dark) { index in
                BarOnStage(content: reply, moment: BarMoment(formed: [0.12, 0.4, 0.75, 1][index]))
            }, name: "movimento-3-risposta-\(look)", dark: dark)
            try OffscreenRenderer.picture(MomentsStage(title: tr("La barra cresce con quello che dice (0,32 s)", "The bar grows with what it says (0.32 s)"), moments: times.map(Self.milliseconds), dark: dark) { index in
                GlidingBar(content: thinking, size: growing.frame(at: times[index]).size)
            }, name: "movimento-4-cresce-\(look)", dark: dark)
        }
    }

    private static func milliseconds(_ time: TimeInterval) -> String { "\(Int((time * 1000).rounded())) ms" }

    @Test("The reply at each size the owner may choose")
    func sizes() throws {
        let long = tr("Ho letto la pagina: parla di tre offerte per Parigi. La più economica parte da Malpensa venerdì alle 7:10 e costa 84 euro, con un solo bagaglio a mano; le altre due partono la sera e costano di più.", "I read the page: it has three offers for Paris. The cheapest leaves on Friday at 7:10 AM and costs $84, with one carry-on bag; the other two leave in the evening and cost more.")
        let reply = try #require(BarScenes.content([.heard(tr("riassumi questa pagina", "summarize this page")), .state(.idle), .spoke(long)]))
        let step = try #require(BarScenes.content([.heard(BarScenes.sentence), .state(.thinking)]))
        for dark in [false, true] {
            let stage = VStack(alignment: .leading, spacing: 18) {
                ForEach(BarTextSize.allCases) { size in
                    BarView(content: reply, size: size)
                    BarView(content: step, size: size)
                }
            }
            .padding(24)
            .background { PlainBackdrop(dark: dark) }
            try OffscreenRenderer.picture(stage, name: "grandezze-\(dark ? "dark" : "light")", dark: dark, scale: 1)
        }
    }

    @Test("Reduce Transparency and Increase Contrast: the slab is solid, the edges are strong")
    func accessibility() throws {
        let contents = [
            BarScenes.content(continuous: true, []), BarScenes.content([.state(.listening), .partial(tr("apri le impostazioni del", "open Wi-Fi set"))]),
            BarScenes.content([.heard(tr("manda il file a Marco", "send the file to Alex")), .state(.idle), .spoke(tr("Quale Marco: Rossi o Bianchi?", "Which Alex: Reed or Stone?"))]),
            BarScenes.content(AsideScenes.task + [.performed(.press(4), .ok), .aside(AsideScenes.short, done: true)]),
        ].compactMap { $0 }
        for dark in [false, true] {
            let stage = VStack(alignment: .leading, spacing: 22) {
                ForEach(Array(contents.enumerated()), id: \.offset) { _, content in BarOnStage(content: content) }
            }
            .padding(34)
            .background { WallpaperForAccessibility() }
            .clipped()
            let look = dark ? "dark" : "light"
            try OffscreenRenderer.picture(stage.environment(\._accessibilityReduceTransparency, true), name: "accesso-1-riduci-trasparenza-\(look)", dark: dark)
            try OffscreenRenderer.picture(stage.environment(\._colorSchemeContrast, .increased), name: "accesso-2-aumenta-contrasto-\(look)", dark: dark, highContrast: true)
        }
    }

    private struct WallpaperForAccessibility: View {
        var body: some View { BackdropView(kind: .wallpaper, dark: false) }
    }

    @Test("The menu-bar icon in each state, and the menu")
    func menu() throws {
        for dark in [false, true] {
            let look = dark ? "dark" : "light"
            try OffscreenRenderer.picture(IconStage(dark: dark), name: "menu-1-icona-\(look)", dark: dark)
            try OffscreenRenderer.render(MenuStage(dark: dark), name: "menu-2-ricostruito-\(look)", dark: dark)
            try OffscreenRenderer.picture(
                Image(nsImage: AppIcon.image()).padding(12).background { PlainBackdrop(dark: dark) }, name: "icona-app-\(look)", dark: dark
            )
            try OffscreenRenderer.render(RingStage(dark: dark), name: "cornice-conferma-\(look)", dark: dark)
        }
    }

    @Test("The first window, as it opens and whole; a last reply read whole")
    func windows() throws {
        for granted in [false, true] {
            let permissions = FakePermissions()
            if granted { permissions.grantAll() }
            let onboarding = OnboardingModel(checker: permissions, requester: permissions, scheduler: ManualScheduler())
            onboarding.refresh()
            let voice = VoicePreparationModel(engine: FakeVoiceEngine(), store: InMemoryPreferences(), isModelCached: { false })
            let view = OnboardingView(onboarding: onboarding, voice: voice, apiKey: APIKeyModel(store: FakeSecretStore(), forgetCachedKey: {}), close: {})
            for dark in [false, true] {
                let look = dark ? "dark" : "light"
                let name = granted ? "avvio-2-permessi-dati" : "avvio-1-primo"
                try OffscreenRenderer.render(view, name: "\(name)-\(look)", dark: dark)
                if !granted {
                    try OffscreenRenderer.render(view.page.frame(width: 620).background(SkyColor.window).tint(SkyColor.control), name: "avvio-3-pagina-intera-\(look)", dark: dark)
                }
            }
        }
        for dark in [false, true] {
            try OffscreenRenderer.render(LastReplyView(text: AsideScenes.long).fixedSize(horizontal: false, vertical: true), name: "ultima-risposta-\(dark ? "dark" : "light")", dark: dark)
        }
    }

    @Test("The approval panel with a typed text: whole, with a correction just said; too long and not key")
    func approvalTyped() async throws {
        let typed = ApprovalScenes.typed
        for (name, height, isKey) in [("09-typed", nil, true), ("10-typed-long-not-key", 60, false)] as [(String, CGFloat?, Bool)] {
            // The countdown on the picture is counted from now.
            let scheduler = ManualScheduler()
            scheduler.advance(by: Date().timeIntervalSince(scheduler.now))
            let model = ApprovalModel(scheduler: scheduler)
            let presenter = SilentPresenter()
            model.presenter = presenter
            let asking = Task { await model.request(typed) }
            while !model.isPending { await Task.yield() }
            model.typedTextOverflows(height != nil)
            model.panelKeyStatusChanged(isKey: isKey)
            if isKey { model.ownerSaid(tr("no aspetta, scrivi che ci vediamo domani alle dieci davanti alla stazione, non oggi", "no wait, say we’ll meet tomorrow at ten in front of the station, not today")) }
            let prompt = try #require(model.prompt)
            let view = ApprovalView(
                prompt: prompt, identity: ApprovalAppIdentity(bundleID: "com.example.app"), isLocated: true,
                textBoxHeight: height ?? ApprovalView.naturalTextHeight(of: prompt.typedText ?? ""), model: model
            )
            for dark in [false, true] {
                try OffscreenRenderer.render(view.background(SkyColor.window), name: "approval-\(name)-\(dark ? "dark" : "light")", dark: dark)
            }
            asking.cancel()
            _ = await asking.value
        }
    }

    @Test("The owner's sheet: before and after (needs ONLYSKY_UI_BEFORE=<old pictures>)", .enabled(if: PreviewOutput.before != nil))
    func summary() throws {
        let before = try #require(PreviewOutput.before)
        // Drawn again here, so the sheet is never older than the views.
        let previews = UIPreviewTests()
        try previews.bar()
        try previews.approval()
        try previews.settings()
        let after = try #require(PreviewOutput.folder)
        func image(_ folder: URL, _ name: String) throws -> NSImage {
            let representation = try #require(NSImageRep(contentsOf: folder.appendingPathComponent(name + ".png")))
            let image = NSImage(size: NSSize(width: CGFloat(representation.pixelsWide) / 2, height: CGFloat(representation.pixelsHigh) / 2))
            image.addRepresentation(representation)
            return image
        }
        let rows = try [
            ("A riposo", "bar-01-resting-light"), ("In ascolto", "bar-03-hearing-light"), ("Una risposta", "bar-08-reply-light"),
            ("Un compito in corso", "bar-06-action-done-light"), ("Un compito, scuro", "bar-06-action-done-dark"),
            ("La conferma", "approval-01-planner-control-light"), ("Impostazioni", "settings-general-light"),
        ].map {
            try SummarySheet.Row(
                label: $0.0, note: $0.0 == "Impostazioni" ? "(le schede di prima, fuori dallo schermo, non si disegnano)" : nil,
                before: image(before, $0.1), after: image(after, $0.1)
            )
        }
        try OffscreenRenderer.picture(SummarySheet(rows: rows), name: "00-riepilogo", dark: false)
    }
}
