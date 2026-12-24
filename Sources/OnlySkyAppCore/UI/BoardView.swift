// OnlySkyAppCore — the live board: one large slab with the title on top, the diagram, and a quiet foot that always says
// whether OnlySky is listening: its orb, the last words heard, and the buttons.
//
// The diagram is one drawing (`BoardPainter`), so sixty boxes and their arrows glide as one; frames are drawn only while something
// moves (`BoardStage`). Every button goes through `UserInput`, like all of OnlySky's own controls.
import OnlySkyCore
import SwiftUI

public struct BoardView: View {
    static let headHeight: CGFloat = 46
    static let footHeight: CGFloat = 48
    static let sides: CGFloat = 22

    /// The room left for the diagram in a window of this size.
    public static func room(in window: CGSize) -> CGSize {
        CGSize(width: window.width, height: max(0, window.height - headHeight - footHeight))
    }

    @ObservedObject var model: BoardModel
    @ObservedObject var stage: BoardStage
    /// The window is up and Reduce Motion is off.
    let animates: Bool
    /// For still pictures: this moment of a glide.
    var frozen: Date?

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    public init(model: BoardModel, stage: BoardStage, animates: Bool) {
        self.model = model
        self.stage = stage
        self.animates = animates
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: SkyRadius.slab, style: .continuous) }
    private var diagram: BoardDiagram { model.display?.diagram ?? BoardDiagram() }
    private var isDrawing: Bool { model.display?.isDrawing ?? false }

    public var body: some View {
        VStack(spacing: 0) {
            head
            board
            foot.overlay(alignment: .top) {
                Rectangle()
                    .fill(SkyColor.text.opacity(contrast == .increased ? SkyOpacity.hairlineContrast : SkyOpacity.hairline))
                    .frame(height: contrast == .increased ? 1 : 0.5)
                    .padding(.horizontal, Self.sides)
            }
        }
        .clipShape(shape)
        .skySurface(shape)
    }

    // MARK: - Title

    private var head: some View {
        Text(verbatim: diagram.title.isEmpty ? BoardTexts.menuTitle : diagram.title)
            .font(SkyType.approvalSubject)
            .foregroundStyle(diagram.title.isEmpty ? SkyColor.secondary : SkyColor.text)
            .lineLimit(1)
            .truncationMode(.tail)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Self.sides)
            .padding(.top, SkySpace.xs)
            .frame(height: Self.headHeight)
            // The diagram's own line says it.
            .accessibilityHidden(true)
    }

    // MARK: - The diagram

    private var board: some View {
        ZStack {
            TimelineView(.animation(paused: !stage.isMoving)) { frame in
                // At rest the clock's last date may be before the glide's end.
                let scene = frozen.map(stage.scene) ?? (stage.isMoving ? stage.scene(at: frame.date) : stage.now)
                Canvas { context, _ in
                    BoardPainter(isDark: scheme == .dark, highContrast: contrast == .increased).draw(scene, in: context)
                }
            }
            .mask { edges }
            if diagram.nodes.isEmpty {
                Text(verbatim: isDrawing ? BoardTexts.empty : BoardTexts.emptyStopped)
                    .font(Font(SkyType.reply))
                    .foregroundStyle(SkyColor.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Self.sides)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self, of: \.size) { stage.resize($0) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BoardTexts.summary(diagram))
    }

    /// The drawing fades where it goes on past the window: there is more to scroll to.
    private var edges: some View {
        let hidden = stage.hidden
        func fade(_ length: CGFloat) -> CGFloat { min(26, length) }
        return VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: fade(hidden.top))
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: fade(hidden.bottom))
        }
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: fade(hidden.leading))
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: fade(hidden.trailing))
            }
        }
    }

    // MARK: - The foot

    private var foot: some View {
        HStack(spacing: SkySpace.m) {
            SkyOrb(mark: isDrawing ? .listening : .resting, size: SkySize.stripOrb, animates: animates, frozen: frozen?.timeIntervalSinceReferenceDate)
                .accessibilityHidden(true)
            words.frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                button(isDrawing ? BoardTexts.stop : BoardTexts.resume, "toggle", isMain: true) { model.toggleDrawing() }
                button(BoardTexts.undo, "undo") { model.undo() }.disabled(model.display?.canUndo != true)
                button(BoardTexts.copy, "copy") { model.copy() }.disabled(diagram.nodes.isEmpty)
                button(BoardTexts.save, "save") { model.save() }.disabled(diagram.nodes.isEmpty)
                button(BoardTexts.close, "close") { model.close() }
            }
            .fixedSize()
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { stage.buttons = $0 }
        }
        .padding(.leading, Self.sides - 4)
        .padding(.trailing, SkySpace.l)
        .frame(height: Self.footHeight)
    }

    @ViewBuilder
    private var words: some View {
        if let notice = model.notice {
            line(notice, SkyColor.text)
        } else if isDrawing, !model.hearing.isEmpty {
            LastWords(words: model.hearing)
        } else {
            line(isDrawing ? BoardTexts.listening : model.display?.why ?? BoardTexts.stopped, SkyColor.secondary)
        }
    }

    /// Why it stopped may need two lines.
    private func line(_ text: String, _ color: Color) -> some View {
        Text(verbatim: text).font(Font(SkyType.detail)).foregroundStyle(color).lineLimit(2).truncationMode(.tail).help(text)
    }

    private func button(_ title: String, _ name: String, isMain: Bool = false, _ action: @escaping @MainActor () -> Void) -> some View {
        Button {
            if UserInput.allows(.guarded, "board \(name)") { action() }
        } label: {
            Text(verbatim: title)
        }
        .buttonStyle(BoardButtonStyle(isMain: isMain))
    }
}

/// The end of what was heard, on one line: what is older leaves on the left, fading.
struct LastWords: View {
    let words: String

    var body: some View {
        let line = Text(verbatim: words).font(Font(SkyType.sentence)).foregroundStyle(SkyColor.text).lineLimit(1).fixedSize()
        ViewThatFits(in: .horizontal) {
            line
            line
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
                .mask {
                    HStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 44)
                        Color.black
                    }
                }
        }
    }
}

private struct BoardButtonStyle: ButtonStyle {
    let isMain: Bool

    func makeBody(configuration: Configuration) -> some View {
        Look(label: configuration.label, isPressed: configuration.isPressed, isMain: isMain)
    }

    private struct Look: View {
        let label: Configuration.Label
        let isPressed: Bool
        let isMain: Bool
        @State private var isOver = false
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.colorSchemeContrast) private var contrast

        var body: some View {
            let ink = isMain ? SkyColor.accent : SkyColor.text
            label
                .font(Font(SkyType.detail).weight(.medium))
                .foregroundStyle(ink)
                .lineLimit(1)
                .padding(.horizontal, 11)
                .frame(height: 28)
                .background(ink.opacity((isPressed ? 0.16 : isOver && isEnabled ? 0.11 : 0.06) + (isMain ? 0.03 : 0)), in: Capsule())
                .overlay { if contrast == .increased { Capsule().strokeBorder(ink.opacity(SkyOpacity.hairlineContrast), lineWidth: 1) } }
                .contentShape(Capsule())
                .opacity(isEnabled ? 1 : 0.4)
                .onHover { isOver = $0 }
        }
    }
}
