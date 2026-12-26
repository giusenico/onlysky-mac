// A `type` action is approved on its WHOLE text: the panel shows every character (sanitised, never
// clipped silently) with a count, in a scrollable box; when the text does not fit, the button is refused until the
// end has been shown once, and the 0.7 s arming restarts from that moment.
import AppKit
import Foundation
import OnlySkyContract
import OnlySkyPlatform
import Testing
@testable import OnlySkyAppCore

private func typing(_ text: String, element: Int? = nil, label: String? = nil) -> ConfirmationRequest {
    ConfirmationRequest(action: .type(element: element, text: text), targetLabel: label, appName: "Terminale", reason: "app sensibile")
}

private func prompt(_ request: ConfirmationRequest) -> ApprovalPrompt {
    ApprovalPrompt(id: 1, request: request, deadline: Date())
}

@Suite("Typed text: what the panel shows")
struct TypedTextPromptTests {
    @Test("The whole text, however long (up to the DSL's 2000), with a count; no «…»")
    func wholeText() throws {
        let harmlessThenDamage = String(repeating: "echo ok; ", count: 40) + "rm -rf ~/Documenti"
        let shown = try #require(prompt(typing(harmlessThenDamage)).typedText)
        #expect(shown == harmlessThenDamage)
        #expect(shown.hasSuffix("rm -rf ~/Documenti"))
        #expect(!shown.contains("…"))
        #expect(prompt(typing(harmlessThenDamage)).typedCountText == "\(harmlessThenDamage.count) caratteri")
        let full = String(repeating: "x", count: 2000)
        #expect(prompt(typing(full)).typedText == full)
        #expect(prompt(typing(full)).typedCountText == "2.000 caratteri")
        #expect(prompt(typing("a")).typedCountText == "1 carattere")
        #expect(prompt(typing("")).typedCountText == "0 caratteri")
    }

    @Test("Beyond the cap the cut is said, never silent; the count is the real length")
    func overCap() throws {
        let text = String(repeating: "y", count: ApprovalPrompt.typedTextCap + 25)
        let shown = try #require(prompt(typing(text)).typedText)
        #expect(shown.hasPrefix(String(repeating: "y", count: ApprovalPrompt.typedTextCap)))
        #expect(shown.hasSuffix("… (altri 25 caratteri non mostrati)"))
        #expect(prompt(typing(text)).typedCountText == "2.025 caratteri")
    }

    @Test("Sanitised: line breaks ⏎, control characters made visible, format characters named, no layout tricks")
    func sanitised() throws {
        let shown = try #require(prompt(typing("ls\ncd /\r\nexit\u{2028}x\ty\u{1B}[2J\u{7F}\u{202E}gnp.exe\u{200B}")).typedText)
        #expect(shown == "ls⏎\ncd /⏎\nexit⏎\nx␉y␛[2J␡⟨U+202E⟩gnp.exe⟨U+200B⟩")
        // A new line only where one is typed, each after its ⏎; one at the very end adds no empty line.
        #expect(prompt(typing("ciao\n")).typedText == "ciao⏎")
        #expect(prompt(typing("a\n\nb")).typedText == "a⏎\n⏎\nb")
        // Spaces are kept exactly (what is typed), not collapsed.
        #expect(prompt(typing("a    b")).typedText == "a    b")
        let flood = "a" + String(repeating: "\u{0301}", count: 300)
        #expect(try #require(prompt(typing(flood)).typedText).unicodeScalars.count <= 1 + DisplayText.maxMarksPerCharacter)
    }

    @Test("The action line names where it goes and points at the box; other actions have no box")
    func actionLine() {
        #expect(prompt(typing("ciao")).actionText == "Scrivere il testo qui sotto")
        #expect(prompt(typing("ciao", element: 7)).actionText == "Scrivere il testo qui sotto in questo elemento")
        #expect(prompt(typing("ciao", element: 7, label: "Cerca")).actionText == "Scrivere il testo qui sotto in «Cerca»")
        #expect(prompt(Sample.request).typedText == nil)
        #expect(prompt(Sample.request).typedCountText == nil)
        #expect(ApprovalPrompt.typedHeader == "Testo da scrivere")
    }
}

@Suite("Typed text: box sizing")
struct ApprovalLayoutTests {
    @Test("Fits: the panel grows to show it all, no scrolling")
    func fits() {
        let sizing = ApprovalLayout.sizing(fixedHeight: 300, naturalTextHeight: 120, minPanelHeight: 220, maxPanelHeight: 600)
        #expect(sizing == ApprovalLayout.Sizing(panelHeight: 420, textBoxHeight: 120, overflows: false))
        let tiny = ApprovalLayout.sizing(fixedHeight: 150, naturalTextHeight: 18, minPanelHeight: 220, maxPanelHeight: 600)
        #expect(tiny.panelHeight == 220)
        #expect(!tiny.overflows)
    }

    @Test("Too tall: the panel stops at its maximum and the box scrolls")
    func scrolls() {
        let sizing = ApprovalLayout.sizing(fixedHeight: 300, naturalTextHeight: 900, minPanelHeight: 220, maxPanelHeight: 600)
        #expect(sizing == ApprovalLayout.Sizing(panelHeight: 600, textBoxHeight: 300, overflows: true))
        // Never squeezed below a few lines, even when the fixed rows take most of the room.
        let squeezed = ApprovalLayout.sizing(fixedHeight: 580, naturalTextHeight: 900, minPanelHeight: 220, maxPanelHeight: 600)
        #expect(squeezed.textBoxHeight == ApprovalLayout.minTextBoxHeight)
        #expect(squeezed.overflows)
    }

    @Test("Read as written: no word is cut at the edge of the box; one longer than a line still goes on to the next")
    @MainActor
    func wrapping() {
        func lines(_ text: String) -> (lines: [String], width: CGFloat) {
            let storage = NSTextStorage(string: text, attributes: TypedTextScrollView.attributes)
            let layout = NSLayoutManager(), container = NSTextContainer(size: NSSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
            layout.addTextContainer(container)
            storage.addLayoutManager(layout)
            layout.ensureLayout(for: container)
            var lines: [String] = []
            layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: container)) { _, _, _, glyphs, _ in
                lines.append((text as NSString).substring(with: layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)))
            }
            return (lines, layout.usedRect(for: container).width)
        }
        let words = "Ci vediamo domani mattina alle nove davanti alla stazione, porto io i biglietti per tutti."
        let wrapped = lines(words)
        #expect(wrapped.lines.count > 1 && wrapped.lines.dropLast().allSatisfy { $0.hasSuffix(" ") } && wrapped.lines.joined() == words)
        let token = String(repeating: "x", count: 200)
        let cut = lines(token)
        #expect(cut.lines.count > 1 && cut.lines.joined() == token && cut.width <= 300)
    }

    @Test("The end counts as shown when the visible part reaches the content's end (2 pt tolerance)")
    func endReached() {
        #expect(!ApprovalLayout.isScrolledToEnd(visibleMaxY: 300, contentHeight: 900))
        #expect(ApprovalLayout.isScrolledToEnd(visibleMaxY: 898.5, contentHeight: 900))
        #expect(ApprovalLayout.isScrolledToEnd(visibleMaxY: 900, contentHeight: 900))
        #expect(ApprovalLayout.isScrolledToEnd(visibleMaxY: 120, contentHeight: 100))
    }
}

@Suite("Typed text: approval only after the end was shown")
@MainActor
struct TypedTextApprovalTests {
    private func make() -> (ApprovalModel, ManualScheduler, FakePresenter) {
        let scheduler = ManualScheduler()
        let presenter = FakePresenter()
        let model = ApprovalModel(scheduler: scheduler, uptime: { scheduler.uptime })
        model.presenter = presenter
        return (model, scheduler, presenter)
    }

    private func begin(_ model: ApprovalModel, _ request: ConfirmationRequest) async -> Task<ConfirmationReply, Never> {
        let task = Task { @MainActor in await model.request(request) }
        _ = await eventually { model.prompt != nil }
        return task
    }

    @Test("Overflowing text: «Scorri per leggere tutto»; the button refused with a visible hint until the end is shown")
    func refusedUntilEnd() async {
        let (model, scheduler, _) = make()
        let task = await begin(model, typing(String(repeating: "a", count: 1500)))
        model.typedTextOverflows(true)
        #expect(model.needsScrollToEnd)
        #expect(ApprovalModel.scrollToReadText == "Scorri per leggere tutto")
        scheduler.advance(by: 5)
        #expect(!model.click(at: scheduler.uptime))
        #expect(model.mustScrollNotice)
        #expect(ApprovalModel.mustScrollText == "Per approvare, scorri prima fino alla fine del testo")
        #expect(model.prompt != nil)

        model.typedTextScrolledToEnd()
        #expect(!model.needsScrollToEnd)
        #expect(!model.mustScrollNotice)
        // The arming restarts from the moment the end was shown.
        let shownAt = scheduler.uptime
        #expect(!model.click(at: shownAt + ApprovalModel.armingDelay - 0.05))
        #expect(model.click(at: shownAt + ApprovalModel.armingDelay + 0.001))
        model.denyPending()                                  // no-op once answered; never hangs on failure
        #expect(await task.value == .approved)
    }

    @Test("Once the end was shown, a later overflow report (the box laid out again) does not bring the gate back")
    func endShownStays() async {
        let (model, scheduler, _) = make()
        let task = await begin(model, typing(String(repeating: "a", count: 1500)))
        model.typedTextOverflows(true)
        model.typedTextScrolledToEnd()
        model.typedTextOverflows(true)
        #expect(!model.needsScrollToEnd)
        scheduler.advance(by: ApprovalModel.armingDelay + 0.01)
        #expect(model.click(at: scheduler.uptime))
        model.denyPending()
        #expect(await task.value == .approved)
    }

    @Test("Esc denies at once, scrolled or not")
    func escapeAlwaysDenies() async {
        let (model, _, _) = make()
        let task = await begin(model, typing(String(repeating: "a", count: 1500)))
        model.typedTextOverflows(true)
        #expect(model.handleKey(.escape))
        model.denyPending()
        #expect(await task.value == .denied)
    }

    @Test("Text that fits: approval as before (arming from the panel's appearance)")
    func fitsAsBefore() async {
        let (model, scheduler, _) = make()
        let task = await begin(model, typing("ls"))
        model.typedTextOverflows(false)
        #expect(!model.needsScrollToEnd)
        scheduler.advance(by: ApprovalModel.armingDelay)
        #expect(model.click(at: scheduler.uptime))
        model.denyPending()
        #expect(await task.value == .approved)
    }

    @Test("Reaching the end later again does not restart the arming; the state does not carry to the next request")
    func endOnceAndReset() async {
        let (model, scheduler, _) = make()
        var task = await begin(model, typing(String(repeating: "a", count: 1500)))
        model.typedTextOverflows(true)
        model.typedTextScrolledToEnd()
        scheduler.advance(by: ApprovalModel.armingDelay)
        model.typedTextScrolledToEnd()                       // scrolled up and down again
        #expect(model.click(at: scheduler.uptime))
        model.denyPending()
        #expect(await task.value == .approved)

        task = await begin(model, typing(String(repeating: "b", count: 1500)))
        #expect(!model.needsScrollToEnd)
        #expect(!model.mustScrollNotice)
        model.typedTextOverflows(true)
        #expect(model.needsScrollToEnd)
        model.denyPending()
        #expect(!model.needsScrollToEnd)
        _ = await task.value
        model.typedTextScrolledToEnd()                       // no panel: ignored
        model.typedTextOverflows(true)
        #expect(!model.needsScrollToEnd)
    }

    @Test("Trusted ↓ / Page Down page through the box and End jumps to its end; the same keys from OnlySky do nothing")
    func keyboardScrolling() async {
        let (model, _, _) = make()
        let task = await begin(model, typing(String(repeating: "a", count: 1500)))
        model.typedTextOverflows(true)
        #expect(!model.handleKey(.key(125)))
        #expect(model.scrollRequest?.kind == .pageDown)
        let first = model.scrollRequest?.id
        _ = model.handleKey(.key(121))
        #expect(model.scrollRequest?.kind == .pageDown)
        #expect(model.scrollRequest?.id != first)
        _ = model.handleKey(.key(119))
        #expect(model.scrollRequest?.kind == .end)
        let last = model.scrollRequest
        _ = model.handleKey(.key(119, sourcePID: 4242))
        _ = model.handleKey(.key(121, userData: SyntheticEventMarker.userData))
        _ = model.handleKey(.key(125, isRepeat: true))
        #expect(model.scrollRequest == last)
        #expect(model.untrustedNotice == nil)                   // not an answer key: nothing to report
        #expect(model.needsScrollToEnd)                      // a scroll request alone is not "shown"
        model.denyPending()
        _ = await task.value
    }
}
