// OnlySkyAppCore — a page of «cosa posso dire?»: the sentences in the type of the bar's replies and at its size, the headings small. The same slab
// as the bar.
import OnlySkyCore
import SwiftUI

public struct HelpView: View {
    /// At the standard size; wide enough for the longest sentence on one line.
    static let width: CGFloat = 420

    let page: HelpPage
    var size: BarTextSize
    /// The room there is on the screen.
    var maxWidth: CGFloat
    var turn: () -> Void

    public init(page: HelpPage, size: BarTextSize = .standard, maxWidth: CGFloat = .infinity, turn: @escaping () -> Void = {}) {
        self.page = page
        self.size = size
        self.maxWidth = maxWidth
        self.turn = turn
    }

    private var type: BarType { BarType(size) }

    public var body: some View {
        let scale = type.scale
        VStack(alignment: .leading, spacing: SkySpace.l * scale) {
            ForEach(page.groups, id: \.heading.english) { group in
                VStack(alignment: .leading, spacing: SkySpace.s * scale) {
                    Text(verbatim: group.heading.text)
                        .font(Font(type.detail).weight(.semibold))
                        .foregroundStyle(SkyColor.secondary)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(group.sentences, id: \.english) { sentence in
                        Text(verbatim: sentence.text).font(Font(type.reply)).foregroundStyle(SkyColor.text)
                    }
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: SkySpace.m * scale) {
                Text(verbatim: HelpTexts.foot(page))
                Spacer(minLength: 0)
                if page.count > 1 { Text(verbatim: HelpTexts.number(page)).monospacedDigit().fixedSize() }
            }
            .font(Font(type.detail))
            .foregroundStyle(SkyColor.secondary)
            .padding(.top, SkySpace.xs * scale)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, SkySpace.xl * scale)
        .padding(.vertical, SkySpace.l * scale + SkySpace.xs)
        .frame(width: min(maxWidth, (Self.width * scale).rounded()), alignment: .leading)
        .skySurface(RoundedRectangle(cornerRadius: SkyRadius.slab * scale, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(perform: turn)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(HelpTexts.title)
        .accessibilityAction(named: Text(verbatim: HelpTexts.next), turn)
    }
}
