// OnlySkyAppCore — the menu's «Ultima risposta…»: the whole reply (the bar shows at most 6 lines), selectable, in the
// same type and with the same orb as on the bar.
import SwiftUI

public struct LastReplyView: View {
    let text: String

    public init(text: String) {
        self.text = text
    }

    public var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: BarLayout.orbSpacing) {
                SkyOrb(mark: .reply)
                    .accessibilityHidden(true)
                Text(verbatim: text)
                    .font(Font(SkyType.reply))
                    .lineSpacing(SkyType.replyLineSpacing)
                    .foregroundStyle(SkyColor.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, BarLayout.loneTextDrop)
            }
            .padding(SkySpace.xl)
        }
        .frame(width: 560)
        .frame(minHeight: 120, maxHeight: 480)
        .background(SkyColor.window)
    }
}
