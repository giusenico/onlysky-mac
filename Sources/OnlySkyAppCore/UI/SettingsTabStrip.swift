// OnlySkyAppCore — the settings' tabs: a strip of buttons (symbol and title), the open one on a raised pill. Each is an
// ordinary button for the keyboard and for VoiceOver («selezionato» on the open one); ⌃⇥ and ⌃⇧⇥ go round them, as in a
// system tab view.
import SwiftUI

struct SettingsTabStrip: View {
    let tab: SettingsTab
    let choose: (SettingsTab) -> Void

    var body: some View {
        HStack(spacing: SkySpace.hair) {
            ForEach(SettingsTab.allCases) { each in
                Button { choose(each) } label: { label(each) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: each.title))
                    .accessibilityAddTraits(each == tab ? .isSelected : [])
            }
        }
        .padding(3)
        .background(SkyColor.text.opacity(0.06), in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
        .background {
            Group {
                Button("") { choose(Self.next(after: tab, by: 1)) }.keyboardShortcut(.tab, modifiers: .control)
                Button("") { choose(Self.next(after: tab, by: -1)) }.keyboardShortcut(KeyEquivalent("\u{19}"), modifiers: [.control, .shift])
            }
            .opacity(0)
            .focusable(false)
            .accessibilityHidden(true)
        }
        .padding(.top, SkySpace.s)
        .padding(.horizontal, SettingsLayout.margin)
    }

    private func label(_ each: SettingsTab) -> some View {
        let isOpen = each == tab
        return HStack(spacing: 6) {
            Image(systemName: each.symbolName)
                .foregroundStyle(isOpen ? SkyColor.accent : SkyColor.secondary)
            Text(verbatim: each.title)
                .foregroundStyle(isOpen ? SkyColor.text : SkyColor.secondary)
        }
        .font(isOpen ? SkyType.heading : SkyType.body)
        .lineLimit(1)
        .frame(maxWidth: .infinity, minHeight: 28)
        .background {
            if isOpen {
                Capsule().fill(SkyColor.raised).shadow(color: .black.opacity(0.14), radius: 2, y: 1)
            }
        }
        .contentShape(Capsule())
    }

    static func next(after tab: SettingsTab, by step: Int) -> SettingsTab {
        let all = SettingsTab.allCases
        let index = all.firstIndex(of: tab) ?? 0
        return all[(index + step + all.count) % all.count]
    }
}
