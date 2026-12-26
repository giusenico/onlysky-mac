// Test-only pictures of «cosa posso dire?»: the first page in each scene, light and dark, at the usual size and at 200 %. Opt-in and
// offscreen as in `UIPreviewRenderer`.
import CoreGraphics
import OnlySkyContract
import OnlySkyCore
import SwiftUI
import Testing
@testable import OnlySkyAppCore

@Suite("UI previews: what can be said", .enabled(if: PreviewOutput.isEnabled), .inEachLanguage)
@MainActor
struct UIPreviewHelpTests {
    @Test("In Safari, in the Finder, while writing, on a selection and in general, light and dark, 100 % and 200 %, and with Increase Contrast")
    func pages() throws {
        let scenes = [
            ("safari", HelpScene(app: .browser, hasControls: true)), ("finder", HelpScene(app: .finder, hasControls: true)), ("writing", HelpScene(isWriting: true)),
            ("selection", HelpScene(isWriting: true, hasSelection: true)), ("general", HelpScene()),
        ]
        for (name, scene) in scenes {
            for (size, percent) in [(BarTextSize.standard, "100"), (.huge, "200")] {
                let page = try #require(HelpPages.pages(for: scene, size: size).first)
                for dark in [false, true] {
                    let look = dark ? "dark" : "light"
                    try OffscreenRenderer.picture(Self.stage(page, size, dark), name: "help-\(name)-\(percent)-\(look)", dark: dark, scale: size == .huge ? 1 : 2)
                    guard name == "safari", size == .standard else { continue }
                    try OffscreenRenderer.picture(
                        Self.stage(page, size, dark).environment(\._colorSchemeContrast, .increased), name: "help-\(name)-contrast-\(look)", dark: dark, highContrast: true
                    )
                }
            }
        }
        for page in HelpPages.pages(for: HelpScene(app: .browser, isWriting: true, hasControls: true)) {
            try OffscreenRenderer.picture(Self.stage(page, .standard, false), name: "help-all-\(page.number)-light", dark: false, scale: 1)
        }
    }

    private static func stage(_ page: HelpPage, _ size: BarTextSize, _ dark: Bool) -> some View {
        HelpView(page: page, size: size)
            .padding(40)
            .background(BackdropView(kind: .page, dark: dark))
            .clipped()
    }
}
