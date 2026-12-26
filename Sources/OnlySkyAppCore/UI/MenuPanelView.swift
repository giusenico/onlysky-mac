// OnlySkyAppCore — the panel under OnlySky's icon, drawn: a piece of sky that says what is going on, with the one control that goes with it,
// and under it the field, the modes, what runs and what is awaited, the last reply, and the rest. What it says is decided in
// `MenuPanelContent.swift`; its window and its guards are `StatusItemController`'s, in the app.
import AppKit
import OnlySkyContract
import OnlySkyKit
import SwiftUI

enum MenuPanelLayout {
    static let radius: CGFloat = 22
    static let headHeight: CGFloat = 112
    static let inset: CGFloat = 14
    static let block: CGFloat = 13
    static let control: CGFloat = 13
    /// More rows than these scroll: the panel must fit the smallest screen.
    static let visibleRows = 3
    static let rowHeight: CGFloat = 50
    /// The accent on a tile that is on.
    static let onTint = 0.16
}

public struct MenuPanelView: View {
    @ObservedObject var model: MenuPanelModel
    let field: CommandFieldView
    /// Its size, whenever it changes.
    let onResize: (CGSize) -> Void

    public init(model: MenuPanelModel, field: CommandFieldView, onResize: @escaping (CGSize) -> Void = { _ in }) {
        self.model = model
        self.field = field
        self.onResize = onResize
    }

    private var snapshot: MenuSnapshot { model.snapshot }
    private func perform(_ command: MenuPanelCommand) { model.perform?(command) }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: MenuPanelLayout.radius, style: .continuous)
        VStack(spacing: 0) {
            MenuHeadView(head: MenuHead(snapshot), animates: model.isOpen, perform: perform)
            VStack(alignment: .leading, spacing: MenuPanelLayout.block) {
                MenuFieldBox(field: field, hint: field.model, shortcut: snapshot.typeShortcut)
                MenuModes(mode: snapshot.mode, perform: perform)
                if !model.rows.isEmpty { going }
                if let reply = snapshot.lastReply { lastReply(reply) }
                tiles
                foot
                if model.showsMore { more }
            }
            .padding(MenuPanelLayout.inset)
        }
        .id(model.language)
        .frame(width: MenuPanelGeometry.width)
        .fixedSize()
        .clipShape(shape)
        // Behind, rim and all: the sky reaches the edge.
        .background { Color.clear.skySurface(shape) }
        .modifier(MenuEdge(shape: shape))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { onResize($0) }
    }

    // MARK: - What is going on

    private var going: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                MenuSectionTitle(MenuPanelTexts.going)
                Spacer(minLength: 0)
                if snapshot.alerts.count > 1 {
                    Button(MenuPanelTexts.removeAlerts) { perform(.removeAllAlerts) }
                        .buttonStyle(.plain).font(SkyType.panelDetail).foregroundStyle(SkyColor.accent).padding(.trailing, SkySpace.xs)
                }
            }
            let rows = VStack(spacing: 0) {
                ForEach(model.rows) { row in
                    if row.id != model.rows.first?.id { MenuLine() }
                    MenuGoingRow(row: row, isShort: model.rows.count > MenuPanelLayout.visibleRows, perform: perform)
                }
            }
            Group {
                if model.rows.count > MenuPanelLayout.visibleRows {
                    // Half a row shows that there are more.
                    ScrollView { rows }.frame(height: (CGFloat(MenuPanelLayout.visibleRows) + 0.5) * MenuPanelLayout.rowHeight)
                } else {
                    rows
                }
            }
            .menuCard()
        }
    }

    private func lastReply(_ reply: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            MenuSectionTitle(StatusMenuLabels.lastReply)
            Button { perform(.lastReply) } label: {
                HStack(spacing: SkySpace.s) {
                    Text(verbatim: reply.split(whereSeparator: \.isNewline).joined(separator: " "))
                        .font(SkyType.panelRow).foregroundStyle(SkyColor.text).lineSpacing(2)
                        .lineLimit(2).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(SkyColor.secondary)
                }
                .padding(.horizontal, SkySpace.m).padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(MenuPress())
            .menuCard()
            .help(MenuPanelTexts.readWhole)
        }
    }

    // MARK: - The rest

    private var tiles: some View {
        HStack(spacing: SkySpace.s) {
            MenuTile(title: BoardTexts.menuTitle, symbol: "point.3.connected.trianglepath.dotted", isOn: snapshot.boardOpen, hint: BoardTexts.menuHint) { perform(.board) }
            MenuTile(title: MenuPanelTexts.help, symbol: "quote.bubble", hint: HelpTexts.menuHint) { perform(.help) }
            if OwnerVoiceTexts.showsInMenu(snapshot.ownerVoice) {
                MenuTile(
                    title: MenuPanelTexts.onlyMe, symbol: "person.wave.2", isOn: snapshot.ownerVoice.onlyOwner,
                    hint: OwnerVoiceTexts.onlyOwnerCaption(available: true)
                ) { perform(.onlyOwner) }
            }
        }
    }

    private var foot: some View {
        HStack(spacing: SkySpace.xs) {
            if let spend = snapshot.spend { MenuSpend(spend: spend) }
            Spacer(minLength: 0)
            MenuFootButton(symbol: "gearshape", title: StatusMenuLabels.settings) { perform(.settings) }
            MenuFootButton(symbol: "ellipsis", title: StatusMenuLabels.more, isOn: model.showsMore) { model.showsMore.toggle() }
        }
        .padding(.leading, SkySpace.xs)
    }

    private var more: some View {
        VStack(spacing: 0) {
            MenuMoreRow(title: StatusMenuLabels.permissionsAndVoice, symbol: "checkmark.shield") { perform(.permissions) }
            MenuLine()
            MenuMoreRow(title: StatusMenuLabels.journal, symbol: "book.closed") { perform(.journal) }
            MenuLine()
            MenuMoreRow(title: StatusMenuLabels.quit, symbol: "power", key: "⌘Q") { perform(.quit) }
        }
        .menuCard()
    }
}

// MARK: - The sky

struct MenuHeadView: View {
    let head: MenuHead
    var animates = false
    let perform: (MenuPanelCommand) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// White words lie on it down to three quarters of its height: deeper than in the orb, with the light only under them (`SkyDesignTests`).
    static let shade = 0.14
    static let places: [CGFloat] = [0, 0.92, 1.2]

    var body: some View {
        HStack(spacing: MenuPanelLayout.inset) {
            glyph.foregroundStyle(.white).frame(width: 36, height: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: SkySpace.hair) {
                Text(verbatim: head.title).font(SkyType.skyTitle).lineLimit(1).minimumScaleFactor(0.8)
                Text(verbatim: head.detail).font(SkyType.skyDetail).lineLimit(2)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            control
        }
        .padding(.horizontal, 20)
        .padding(.bottom, SkySpace.s)
        .frame(height: MenuPanelLayout.headHeight)
        .background { sky }
    }

    private var sky: some View {
        ZStack {
            Rectangle().fill(LinearGradient(
                stops: zip(head.hour.colors, Self.places).map { Gradient.Stop(color: $0, location: $1) }, startPoint: .top, endPoint: .bottom
            ))
            Color.black.opacity(Self.shade)
            // Clear of the words.
            cloud(width: 126, opacity: 0.2).offset(x: 128, y: 48)
            cloud(width: 120, opacity: 0.16).offset(x: -142, y: 66)
        }
        .animation(animates && !reduceMotion ? SkyMotion.hour : nil, value: head.hour)
        .clipped()
        .accessibilityHidden(true)
    }

    private func cloud(width: CGFloat, opacity: Double) -> some View {
        SkyCloud().fill(.white.opacity(opacity)).frame(width: width, height: width / SkyCloud.aspect)
    }

    @ViewBuilder
    private var glyph: some View {
        switch head.glyph {
        case .cloud: SkyCloud().frame(width: 34, height: 34 / SkyCloud.aspect)
        case .wave:
            TimelineView(.animation(minimumInterval: SkyMotion.orbFrameInterval, paused: !animates || reduceMotion)) { context in
                SkyWave(levels: animates && !reduceMotion ? SkyWave.levels(at: context.date.timeIntervalSinceReferenceDate) : SkyWave.still, size: 50)
            }
        case .dots: Image(systemName: "ellipsis").font(.system(size: 28, weight: .heavy))
        case .kite: Kite().frame(width: 25, height: 28)
        case .exclamation: Image(systemName: "exclamationmark").font(.system(size: 30, weight: .heavy))
        }
    }

    /// Always in the same place, whatever it is.
    @ViewBuilder
    private var control: some View {
        switch head.control {
        case .listening(let isOn):
            Button { perform(.continuousListening) } label: { MenuSwitch(isOn: isOn, tint: head.hour.colors[0]) }
                .buttonStyle(MenuPress())
                .accessibilityRepresentation {
                    Toggle(StatusMenuLabels.continuousListening, isOn: Binding(get: { isOn }, set: { _ in perform(.continuousListening) }))
                }
                .help("\(StatusMenuLabels.continuousListening): \(StatusMenuLabels.continuousListeningHint)")
        case .stop:
            pill(MenuPanelTexts.stop, symbol: "stop.fill") { perform(.stop) }
                .accessibilityLabel(StatusMenuLabels.stop)
                .help("\(StatusMenuLabels.stop) (\(StatusMenuLabels.stopHint))")
        case .need(let need):
            pill(need.button) { perform(.need(need)) }
        }
    }

    private func pill(_ title: String, symbol: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .bold)) }
                Text(verbatim: title).font(.system(size: MenuPanelLayout.control, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(head.hour.colors[0])
            .padding(.horizontal, 14).frame(height: 32)
            .background(.white, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(MenuPress())
        .fixedSize()
    }
}

/// White on the sky: full when on, only its edge when off.
private struct MenuSwitch: View {
    let isOn: Bool
    let tint: Color

    var body: some View {
        Capsule(style: .circular)
            .fill(.white.opacity(isOn ? 1 : 0.22))
            .overlay(Capsule(style: .circular).strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle().fill(isOn ? tint : .white).padding(4)
            }
            .frame(width: 48, height: 28)
            .contentShape(Capsule(style: .circular))
    }
}

// MARK: - Asking

private struct MenuFieldBox: View {
    let field: CommandFieldView
    @ObservedObject var hint: CommandFieldModel
    let shortcut: TypeShortcut

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: SkySpace.s) {
                MenuField(field: field).frame(height: 20)
                if shortcut != .off { SkyKeycap(label: shortcut.title.replacingOccurrences(of: "⇧", with: "⇧ ")).fixedSize() }
            }
            .padding(.leading, MenuPanelLayout.inset).padding(.trailing, 9)
            .frame(height: 42)
            .background(SkyColor.field, in: shape)
            .overlay(shape.strokeBorder(contrast == .increased ? SkyColor.text : SkyColor.edge.opacity(0.7), lineWidth: 1))
            if let hint = hint.hint {
                Text(verbatim: hint).font(SkyType.panelDetail).foregroundStyle(SkyColor.error).padding(.horizontal, SkySpace.xs)
            }
        }
    }
}

/// The app's own field: it is the one that is focused, emptied and guarded.
private struct MenuField: NSViewRepresentable {
    let field: CommandFieldView

    func makeNSView(context: Context) -> CommandFieldView { field }
    func updateNSView(_ view: CommandFieldView, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: CommandFieldView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? nsView.frame.width, height: 20)
    }
}

private struct MenuModes: View {
    let mode: ModeDisplay
    let perform: (MenuPanelCommand) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: SkySpace.hair) {
                segment(.dryRun, symbol: "hand.point.up.left")
                segment(.act, symbol: "cursorarrow.click")
            }
            .padding(3)
            .background(SkyColor.text.opacity(0.07), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            Text(verbatim: MenuPanelTexts.caption(mode))
                .font(SkyType.panelDetail).foregroundStyle(SkyColor.secondary).padding(.horizontal, SkySpace.xs)
        }
    }

    private func segment(_ each: ExecutionMode, symbol: String) -> some View {
        let isOn = mode.selected == each, shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button { perform(.mode(each)) } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol).foregroundStyle(isOn ? SkyColor.accent : SkyColor.secondary)
                Text(verbatim: ModeDisplay.name(of: each)).foregroundStyle(isOn ? SkyColor.text : SkyColor.secondary)
            }
            .font(.system(size: 14, weight: isOn ? .semibold : .regular))
            .frame(maxWidth: .infinity, minHeight: 34)
            .background { if isOn { shape.fill(SkyColor.raised).shadow(color: .black.opacity(0.14), radius: 2, y: 1) } }
            .overlay { if mode.pending == each { shape.strokeBorder(SkyColor.accent, style: StrokeStyle(lineWidth: 1, dash: [4, 3])) } }
            .contentShape(shape)
        }
        .buttonStyle(MenuPress())
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .help(ModeTexts.menuTitle(each))
    }
}

// MARK: - Pieces

private struct MenuGoingRow: View {
    let row: MenuRow
    /// One line of words: every row is as tall as the others.
    let isShort: Bool
    let perform: (MenuPanelCommand) -> Void

    private var isTask: Bool { if case .task = row.id { true } else { false } }

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: isTask ? "gearshape.2" : "bell").font(.system(size: 14)).foregroundStyle(SkyColor.accent).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: row.text).font(SkyType.panelRow).foregroundStyle(SkyColor.text).lineLimit(isShort ? 1 : 2)
                if let detail = row.detail { Text(verbatim: detail).font(SkyType.panelDetail).foregroundStyle(SkyColor.secondary).monospacedDigit() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: remove) {
                Image(systemName: isTask ? "stop.fill" : "xmark")
                    .font(.system(size: isTask ? 9 : 10, weight: .bold)).foregroundStyle(SkyColor.text)
                    .frame(width: 26, height: 26).background(SkyColor.text.opacity(0.1), in: Circle()).contentShape(Circle())
            }
            .buttonStyle(MenuPress())
            .accessibilityLabel("\(row.removal): \(row.text)")
            .help(row.removal)
        }
        .help(row.text)
        .padding(.horizontal, SkySpace.m).padding(.vertical, 7)
        .frame(minHeight: MenuPanelLayout.rowHeight)
    }

    private func remove() {
        switch row.id {
        case .task(let id): perform(.stopTask(id))
        case .alert(let id): perform(.removeAlert(id))
        }
    }
}

private struct MenuTile: View {
    let title: String
    let symbol: String
    var isOn = false
    let hint: String
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: MenuPanelLayout.inset, style: .continuous)
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(SkyColor.accent).frame(height: 20)
                Text(verbatim: title).font(SkyType.panelDetail).foregroundStyle(SkyColor.text).lineLimit(1).minimumScaleFactor(0.85)
            }
            .padding(.horizontal, SkySpace.xs)
            .frame(maxWidth: .infinity, minHeight: 62)
            .contentShape(shape)
        }
        .buttonStyle(MenuPress())
        .background(SkyColor.accent.opacity(isOn ? MenuPanelLayout.onTint : 0), in: shape)
        .background(SkyColor.card, in: shape)
        .modifier(MenuEdge(shape: shape))
        .overlay {
            if isOn {
                shape.strokeBorder(SkyColor.accent, lineWidth: 1.5).allowsHitTesting(false)
                Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(SkyColor.accent)
                    .padding(SkySpace.s).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .help(hint)
    }
}

private struct MenuSpend: View {
    let spend: SpendPresentation

    private var tint: Color {
        switch spend.level {
        case .normal: SkyColor.control
        case .warning: SkyColor.warning
        case .reached, .unreadable: SkyColor.error
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: SkySpace.s) {
                if spend.level != .unreadable {
                    Capsule().fill(SkyColor.text.opacity(0.14)).frame(width: 56, height: 4)
                        .overlay(alignment: .leading) { Capsule().fill(tint).frame(width: max(spend.fraction > 0 ? 4 : 0, 56 * spend.fraction), height: 4) }
                }
                Text(verbatim: spend.short).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
            }
            if let detail = spend.detail { Text(verbatim: detail).foregroundStyle(tint).lineLimit(2) }
        }
        .font(SkyType.panelDetail).foregroundStyle(SkyColor.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spend.accessibilityText)
        .help(spend.toolTip ?? spend.title)
    }
}

private struct MenuFootButton: View {
    let symbol: String
    let title: String
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(isOn ? SkyColor.text : SkyColor.secondary)
                .frame(width: 30, height: 28)
                .background(SkyColor.text.opacity(isOn ? 0.1 : 0), in: RoundedRectangle(cornerRadius: SkyRadius.field, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(MenuPress())
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .help(title)
    }
}

private struct MenuMoreRow: View {
    let title: String
    let symbol: String
    var key: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(SkyColor.accent).frame(width: 20)
                Text(verbatim: title).font(SkyType.panelRow).foregroundStyle(SkyColor.text)
                Spacer(minLength: 0)
                if let key { Text(verbatim: key).font(SkyType.panelDetail).foregroundStyle(SkyColor.secondary).accessibilityHidden(true) }
            }
            .padding(.horizontal, SkySpace.m).frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(MenuPress())
    }
}

private struct MenuSectionTitle: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(verbatim: title).font(.system(size: 12, weight: .semibold)).foregroundStyle(SkyColor.secondary)
            .padding(.horizontal, SkySpace.xs).accessibilityAddTraits(.isHeader)
    }
}

private struct MenuLine: View {
    var body: some View { Rectangle().fill(SkyColor.text.opacity(SkyOpacity.hairline)).frame(height: 0.5).padding(.leading, SkySpace.m) }
}

/// A press shows at once; the pointer over it too.
private struct MenuPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Pressed(configuration: configuration) }

    private struct Pressed: View {
        let configuration: Configuration
        @State private var isOver = false

        var body: some View {
            configuration.label
                .opacity(configuration.isPressed ? 0.6 : 1)
                .brightness(isOver && !configuration.isPressed ? 0.05 : 0)
                .onHover { isOver = $0 }
        }
    }
}

private struct MenuEdge<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let strong = contrast == .increased
        content.overlay(
            shape.strokeBorder(SkyColor.text.opacity(strong ? SkyOpacity.hairlineContrast : SkyOpacity.hairline * 0.7), lineWidth: strong ? 1 : 0.5).allowsHitTesting(false)
        )
    }
}

private extension View {
    func menuCard() -> some View {
        let shape = RoundedRectangle(cornerRadius: MenuPanelLayout.inset, style: .continuous)
        return background(SkyColor.card, in: shape).clipShape(shape).modifier(MenuEdge(shape: shape))
    }
}
