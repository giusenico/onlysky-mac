// OnlySkyAppCore — words appearing on the bar: each new piece of a sentence or a reply forms from left to right in a
// moment (0.18…0.55 s, whatever its length), and what was already there stays still. The text is laid out whole at
// once, so nothing reflows while it forms. Without movement (Reduce Motion, still pictures) it is simply there.
import SwiftUI

struct FormingText: View {
    let text: String
    var animates = false
    /// For still pictures: how much of the text has formed, 0…1.
    var frozen: Double?

    /// How far the forming has come, in characters (with the soft edge past the end when done).
    @State private var formed: Double
    /// These were there already: always drawn whole.
    @State private var kept: Double = 0

    init(_ text: String, animates: Bool = false, frozen: Double? = nil) {
        self.text = text
        self.animates = animates
        self.frozen = frozen
        _formed = State(initialValue: animates ? 0 : Self.whole(text))
    }

    static func whole(_ text: String) -> Double { Double(text.utf16.count) + SkyMotion.formingEdge }

    /// The characters two versions of a text share from the start: only what follows forms again.
    static func kept(from old: String, to new: String) -> Double {
        Double(zip(old.utf16, new.utf16).prefix { $0 == $1 }.count)
    }

    var body: some View {
        Text(verbatim: text)
            .textRenderer(FormingRenderer(formed: frozen.map { $0 * Self.whole(text) } ?? (animates ? formed : Self.whole(text)), kept: kept))
            .onAppear { if animates { form(from: 0) } }
            .onChange(of: text) { old, new in
                if animates { form(from: Self.kept(from: old, to: new)) } else { formed = Self.whole(new) }
            }
            .onChange(of: animates) { _, moves in if !moves { formed = Self.whole(text) } }
    }

    private func form(from start: Double) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            kept = start
            formed = start
        }
        let missing = max(0, text.utf16.count - Int(start))
        withAnimation(.easeOut(duration: SkyMotion.forming(characters: missing))) { formed = Self.whole(text) }
    }
}

/// Draws the glyphs up to `formed`, the last few half-formed (fading in, rising a point and a half); the first `kept`
/// always whole.
private struct FormingRenderer: TextRenderer, Animatable {
    var formed: Double
    let kept: Double

    var animatableData: Double {
        get { formed }
        set { formed = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        var index = 0
        for line in layout {
            for run in line {
                // A run well inside what has formed is drawn whole.
                if formed >= Double(index + run.count) + SkyMotion.formingEdge {
                    context.draw(run)
                    index += run.count
                    continue
                }
                for glyph in run {
                    let done = Double(index) < kept ? 1 : min(1, max(0, (formed - Double(index)) / SkyMotion.formingEdge))
                    index += 1
                    guard done > 0 else { continue }
                    if done >= 1 {
                        context.draw(glyph)
                    } else {
                        var forming = context
                        forming.opacity = done
                        forming.translateBy(x: 0, y: 1.5 * (1 - done))
                        forming.draw(glyph)
                    }
                }
            }
        }
    }
}
