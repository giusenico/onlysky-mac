// OnlySkyAppCore — the onboarding window's content: three permissions with live status, the voice model (an
// explicit download), the API key, and how to try a command in dry-run. Defence in depth: its buttons refuse
// OnlySky's own synthetic input and actions with no readable event (`UserInput`, guarded).
//
// The look: OnlySky's sky at the top (`SkyBanner`: day, or night in the dark look), then one card per thing to do. «Chiudi»
// stays in sight at the bottom. (Here, not in the app target, so that it can be drawn offscreen and looked at.)
import AppKit
import OnlySkyPlatform
import SwiftUI

/// A window's content whose first pixels are not the window's colour: the title bar takes this one, so the two are one
/// surface (its title is then left to VoiceOver and the Window menu).
@MainActor
public protocol TitleBarColoring {
    static var titleBarColor: NSColor { get }
}

public struct OnboardingView: View, TitleBarColoring {
    /// The banner's zenith.
    public static let titleBarColor = SkyColor.Shades(light: SkyBanner.hour(isDark: false).stops[0], dark: SkyBanner.hour(isDark: true).stops[0]).color

    @ObservedObject var onboarding: OnboardingModel
    @ObservedObject var voice: VoicePreparationModel
    @ObservedObject var apiKey: APIKeyModel
    let close: () -> Void

    public init(onboarding: OnboardingModel, voice: VoicePreparationModel, apiKey: APIKeyModel, close: @escaping () -> Void) {
        self.onboarding = onboarding
        self.voice = voice
        self.apiKey = apiKey
        self.close = close
    }

    public var body: some View {
        VStack(spacing: 0) {
            ScrollView { page }
            footer
        }
        .frame(width: 620, height: 720)
        .background(SkyColor.window)
        .tint(SkyColor.control)
    }

    /// Everything that scrolls (drawn whole in the still pictures).
    var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            SkyBanner(title: "Benvenuto in OnlySky")
            VStack(alignment: .leading, spacing: SkySpace.xl) {
                Text(ModeTexts.onboardingIntro)
                    .font(SkyType.intro)
                    .lineSpacing(SkySpace.hair)
                    .foregroundStyle(SkyColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                section("Permessi", symbol: "lock.open.fill") {
                    VStack(alignment: .leading, spacing: SkySpace.l) {
                        ForEach(onboarding.rows) { row in
                            PermissionRowView(row: row) { action in
                                onboarding.perform(action, for: row.kind)
                            }
                        }
                        Text("Lo stato si aggiorna da solo. I permessi vanno concessi a OnlySky.app; il tasto per parlare si attiva appena c'è l'Accessibilità.")
                            .font(SkyType.caption)
                            .foregroundStyle(SkyColor.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                section("Voce", symbol: "waveform") { VoiceSection(voice: voice) }

                section("Chiave API (facoltativa)", symbol: "key.fill") {
                    VStack(alignment: .leading, spacing: SkySpace.s + SkySpace.hair) {
                        APIKeySection(model: apiKey)
                    }
                }

                section(ModeTexts.onboardingTryTitle, symbol: "hand.point.up.left.fill") {
                    Text("Apri il menu di OnlySky nella barra dei menu, scrivi «scorri giù» e premi Invio: la barra in basso mostra cosa farebbe, senza toccare nulla.")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(SkyType.body)
            .foregroundStyle(SkyColor.text)
            .padding(.horizontal, SkySpace.xl)
            .padding(.top, SkySpace.l)
            .padding(.bottom, SkySpace.xl)
        }
    }

    private var footer: some View {
        HStack {
            Spacer()
            Button("Chiudi", action: close)
                .keyboardShortcut(.cancelAction)
                .controlSize(.large)
        }
        .padding(.horizontal, SkySpace.xl)
        .padding(.vertical, SkySpace.m)
        .overlay(alignment: .top) { Rectangle().fill(SkyColor.text.opacity(SkyOpacity.hairline)).frame(height: 1) }
    }

    private func section<Content: View>(_ title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: SkySpace.s) {
            SkySectionTitle(title, symbol: symbol)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            content().skyCard()
        }
    }
}

/// The sky over the first window: the title over a few still clouds, the horizon fading into the window.
struct SkyBanner: View {
    let title: String

    @Environment(\.colorScheme) private var scheme

    static let height: CGFloat = 132

    static func hour(isDark: Bool) -> SkyHour { isDark ? .blueHour : .day }

    var body: some View {
        let sky = Self.hour(isDark: scheme == .dark)
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                stops: [.init(color: sky.colors[0], location: 0), .init(color: sky.colors[1], location: 0.62), .init(color: sky.colors[2], location: 1)],
                startPoint: .top, endPoint: .bottom
            )
            clouds
            // The horizon.
            LinearGradient(colors: [SkyColor.window.opacity(0), SkyColor.window], startPoint: .top, endPoint: .bottom).frame(height: 40)
            HStack(spacing: SkySpace.l) {
                SkyOrb(mark: .resting, size: SkySize.heroOrb)
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
                    .accessibilityHidden(true)
                Text(title)
                    .font(SkyType.hero)
                    .foregroundStyle(.white)
                    .shadow(color: SkyHour.noon.colors[0].opacity(0.6), radius: 5, y: 1)
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.leading, SkySpace.xl)
            .padding(.bottom, 44)
        }
        .frame(height: Self.height)
        .frame(maxWidth: .infinity)
        .clipped()
    }

    private var clouds: some View {
        GeometryReader { area in
            let faint = scheme == .dark ? 0.12 : 0.3
            ForEach(Array([(0.69, 0.26, 78.0), (0.88, 0.52, 168.0), (0.99, 0.16, 74.0)].enumerated()), id: \.offset) { _, cloud in
                SkyCloud()
                    .fill(.white.opacity(faint))
                    .frame(width: cloud.2, height: cloud.2 / SkyCloud.aspect)
                    .position(x: area.size.width * cloud.0, y: area.size.height * cloud.1)
            }
        }
        .accessibilityHidden(true)
    }
}

struct PermissionRowView: View {
    let row: PermissionRow
    let perform: (PermissionAction) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: SkySpace.m) {
            SkyDot(symbol: row.isGranted ? "checkmark" : "exclamationmark", hour: row.isGranted ? .meadow : .sunset)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(row.title).font(SkyType.heading).foregroundStyle(SkyColor.text)
                    Text(row.statusText).foregroundStyle(row.isGranted ? SkyColor.success : SkyColor.warning)
                }
                .frame(minHeight: SkySize.dot)
                Text(row.purpose)
                    .foregroundStyle(SkyColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !row.actions.isEmpty {
                    HStack {
                        ForEach(row.actions, id: \.title) { action in
                            Button(action.title) {
                                if UserInput.allows(.guarded, "onboarding \(action.title)") { perform(action) }
                            }
                        }
                    }
                    .padding(.top, SkySpace.xs)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

struct VoiceSection: View {
    @ObservedObject var voice: VoicePreparationModel

    var body: some View {
        VStack(alignment: .leading, spacing: SkySpace.s + SkySpace.hair) {
            switch voice.phase {
            case .notPrepared:
                Text("Il riconoscimento vocale gira sul Mac. Il modello va scaricato una volta sola (circa 480 MB); fino ad allora puoi scrivere dal menu di OnlySky.")
                    .foregroundStyle(SkyColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(VoicePreparationModel.downloadButtonTitle) {
                    if UserInput.allows(.guarded, "onboarding voice download") { voice.prepareExplicitly() }
                }
            case .preparing:
                ProgressView {
                    Text("Scarico e preparo il modello vocale… (la prima volta può richiedere qualche minuto)")
                }
                .progressViewStyle(.linear)
            case .ready:
                Label("Voce pronta: tieni premuto il tasto per parlare, o attiva l'ascolto continuo dal menu.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(SkyColor.success)
            case .failed(let message):
                Text(message)
                    .foregroundStyle(SkyColor.warning)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Riprova") {
                    if UserInput.allows(.guarded, "onboarding voice retry") { voice.prepareExplicitly() }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
