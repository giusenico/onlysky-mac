import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

@Suite("ActionPerformer")
struct ActionPerformerTests {
    static let send = UIElement(id: 1, role: "AXButton", label: "Invia", value: nil,
                                frame: rect(100, 100, 80, 30), enabled: true, focused: false, secure: false)
    static let name = UIElement(id: 2, role: "AXTextField", label: "Nome", value: "",
                                frame: rect(100, 200, 200, 24), enabled: true, focused: false, secure: false)
    static let password = UIElement(id: 3, role: "AXTextField", label: "Password", value: nil,
                                    frame: rect(100, 250, 200, 24), enabled: true, focused: false, secure: true)
    static let document = UIElement(id: 4, role: "AXTextArea", label: "Documento", value: "testo lungo",
                                    frame: rect(0, 300, 800, 300), enabled: true, focused: false, secure: false)
    static let snapshot = UISnapshot(appName: "Esempio", bundleID: "com.example.app", windowTitle: "Finestra",
                                     elements: [send, name, password, document], takenAt: Date(timeIntervalSince1970: 1000))

    let env: FakeActorEnvironment
    let performer: ActionPerformer

    init() {
        let env = FakeActorEnvironment()
        for element in Self.snapshot.elements {
            env.targets[element.id] = FakeTarget(from: element)
        }
        self.env = env
        self.performer = ActionPerformer(environment: env)
    }

    func perform(_ action: Action, snapshot: UISnapshot? = ActionPerformerTests.snapshot) async -> ActionOutcome {
        await performer.perform(action, snapshot: snapshot)
    }

    // MARK: press

    @Test("press uses AXPress on the revalidated element")
    func press() async {
        #expect(await perform(.press(1)) == .ok)
        #expect(env.targets[1]!.pressCount == 1)
        #expect(env.clicks.isEmpty)
    }

    @Test("press falls back to a click at the centre when AXPress is unsupported")
    func pressFallback() async {
        env.targets[1]!.pressResult = .unsupported
        #expect(await perform(.press(1)) == .ok)
        #expect(env.clicks == [CGPoint(x: 140, y: 115)])
    }

    @Test("press reports an AXPress failure")
    func pressFailure() async {
        env.targets[1]!.pressResult = .failed("boom")
        #expect(await perform(.press(1)) == .failed("boom"))
    }

    @Test("an element that moved more than 40 pt is stale and is not pressed")
    func staleMoved() async {
        env.targets[1]!.observed = ObservedElement(role: "AXButton", label: "Invia", frame: rect(100, 150, 80, 30), secure: false)
        #expect(await perform(.press(1)) == .staleTarget)
        #expect(env.targets[1]!.pressCount == 0)
    }

    @Test("an element whose label changed is stale")
    func staleLabel() async {
        env.targets[1]!.observed = ObservedElement(role: "AXButton", label: "Elimina", frame: rect(100, 100, 80, 30), secure: false)
        #expect(await perform(.clickElement(1)) == .staleTarget)
        #expect(env.clicks.isEmpty)
    }

    @Test("an element that can no longer be found is stale")
    func staleMissing() async {
        env.targets[1] = nil
        #expect(await perform(.press(1)) == .staleTarget)
    }

    @Test("an element whose observation fails is stale")
    func staleGone() async {
        env.targets[1]!.observed = nil
        #expect(await perform(.press(1)) == .staleTarget)
    }

    @Test("if another app came to the front, element actions are stale")
    func staleOtherApp() async {
        env.frontmost = FrontmostApp(name: "Altro", bundleID: "com.other.app", pid: 200)
        #expect(await perform(.press(1)) == .staleTarget)
        #expect(await perform(.type(element: 2, text: "x")) == .staleTarget)
        #expect(env.sideEffectCount == 0)
    }

    static let inputActions: [Action] = [
        .clickPoint(x: 10, y: 10), .type(element: nil, text: "x"), .key(KeyChord(modifiers: [.cmd], key: "q")),
        .scroll(.down, amount: 1), .clickElement(1), .press(1), .type(element: 2, text: "x"), .type(element: 4, text: "x"),
    ]

    @Test("with a snapshot, every input action is stale when another process is in front", arguments: inputActions)
    func staleFrontmostPID(action: Action) async {
        // Same bundle ID, different process (a second instance): the pid decides.
        env.frontmost = FrontmostApp(name: "Esempio", bundleID: "com.example.app", pid: 101)
        #expect(await perform(action) == .staleTarget)
        #expect(env.sideEffectCount == 0)
    }

    @Test("with a snapshot, input actions are stale when the frontmost app cannot be read", arguments: inputActions)
    func staleFrontmostUnknown(action: Action) async {
        env.frontmost = nil
        #expect(await perform(action) == .staleTarget)
        #expect(env.sideEffectCount == 0)
    }

    @Test("a snapshot the registry does not know is checked by bundle ID")
    func frontmostBundleFallback() async {
        env.snapshotPIDValue = nil
        env.frontmost = FrontmostApp(name: "Esempio", bundleID: "com.example.app", pid: 555)
        #expect(await perform(.key(KeyChord(modifiers: [.cmd], key: "s"))) == .ok)
        env.frontmost = FrontmostApp(name: "Altro", bundleID: "com.other.app", pid: 555)
        #expect(await perform(.key(KeyChord(modifiers: [.cmd], key: "s"))) == .staleTarget)
        #expect(env.keys.count == 1)
    }

    @Test("without a snapshot, point/key/scroll/type actions have nothing to compare and proceed")
    func noSnapshotNoFrontmostCheck() async {
        env.frontmost = FrontmostApp(name: "Altro", bundleID: "com.other.app", pid: 200)
        #expect(await perform(.clickPoint(x: 10, y: 10), snapshot: nil) == .ok)
        #expect(await perform(.key(KeyChord(modifiers: [.cmd], key: "s")), snapshot: nil) == .ok)
        #expect(await perform(.scroll(.down, amount: 1), snapshot: nil) == .ok)
        #expect(await perform(.type(element: nil, text: "x"), snapshot: nil) == .ok)
    }

    // MARK: occlusion (hit-test before clicking)

    @Test("click #N is stale when something else is on top at the click point")
    func clickCovered() async {
        env.hitRelation = { _ in .other }
        #expect(await perform(.clickElement(1)) == .staleTarget)
        #expect(env.mouse.isEmpty) // covered before hovering: the cursor does not even move
        #expect(env.hitTests == [CGPoint(x: 140, y: 115)])
    }

    @Test("click #N: hit-test, move, short pause, hit-test again, then down/up")
    func clickHitsTarget() async {
        let point = CGPoint(x: 140, y: 115)
        #expect(await perform(.clickElement(1)) == .ok)
        #expect(env.hitTests == [point, point])
        #expect(env.mouse == [.move(point), .click(point)])
        #expect(env.sleeps == [ActionPerformer.hoverPauseMs])
    }

    @Test("an overlay revealed by hovering is caught: the cursor moved, but nothing is clicked")
    func clickHoverOverlay() async {
        let env = self.env
        env.hitRelation = { _ in env.moves.isEmpty ? .target : .other }
        #expect(await perform(.clickElement(1)) == .staleTarget)
        #expect(env.moves == [CGPoint(x: 140, y: 115)])
        #expect(env.clicks.isEmpty)
    }

    @Test("click x y re-checks the frontmost app after hovering, right before the click")
    func clickPointFrontmostAfterHover() async {
        let env = self.env
        env.onMove = { env.frontmost = FrontmostApp(name: "Altro", bundleID: "com.other.app", pid: 200) }
        #expect(await perform(.clickPoint(x: 10, y: 10)) == .staleTarget)
        #expect(env.moves == [CGPoint(x: 10, y: 10)])
        #expect(env.clicks.isEmpty)
    }

    @Test("key re-checks the frontmost app after the layout lookup, right before posting")
    func keyFrontmostAfterLookup() async {
        let env = self.env
        env.onLayoutLookup = { env.frontmost = FrontmostApp(name: "Altro", bundleID: "com.other.app", pid: 200) }
        #expect(await perform(.key(KeyChord(modifiers: [.cmd], key: "q"))) == .staleTarget)
        #expect(env.keys.isEmpty)
    }

    @Test("scroll re-checks the frontmost app before every notch")
    func scrollFrontmostPerNotch() async {
        let env = self.env
        env.onScroll = { env.frontmost = FrontmostApp(name: "Altro", bundleID: "com.other.app", pid: 200) }
        #expect(await perform(.scroll(.down, amount: 5)) == .staleTarget)
        #expect(env.scrolls.count == 1)
    }

    @Test("the stale check trusts only the live frontmost read, never the NSWorkspace fallback",
          arguments: inputActions)
    func staleIgnoresWorkspaceFallback(action: Action) async {
        env.frontmost = nil                          // Accessibility could not answer
        env.workspaceFrontmost = FakeActorEnvironment.app // NSWorkspace still says "same app"
        #expect(await perform(action) == .staleTarget)
        #expect(env.sideEffectCount == 0)
    }

    @Test("click #N fails, without clicking, when what is on top cannot be determined")
    func clickHitUnknown() async {
        env.hitRelation = { _ in .unknown }
        #expect(await perform(.clickElement(1)) == .failed("impossibile verificare cosa c'è sopra #1: azione annullata"))
        #expect(env.clicks.isEmpty)
    }

    @Test("a partially clipped element is clicked at the centre of its visible part")
    func clickVisiblePart() async {
        let row = UIElement(id: 9, role: "AXCell", label: "Riga", value: nil,
                            frame: rect(100, 560, 80, 80), enabled: true, focused: false, secure: false)
        let snapshot = UISnapshot(appName: "Esempio", bundleID: "com.example.app", windowTitle: nil, elements: [row], takenAt: Date())
        env.targets[9] = FakeTarget(from: row)
        env.clips[9] = rect(0, 0, 800, 600)
        #expect(await perform(.clickElement(9), snapshot: snapshot) == .ok)
        #expect(env.clicks == [CGPoint(x: 140, y: 580)])
        #expect(env.hitTests == [CGPoint(x: 140, y: 580), CGPoint(x: 140, y: 580)])
    }

    @Test("an element now entirely outside its visible area is stale")
    func clickScrolledOut() async {
        env.clips[1] = rect(0, 0, 800, 90)
        #expect(await perform(.clickElement(1)) == .staleTarget)
        #expect(env.clicks.isEmpty && env.hitTests.isEmpty)
    }

    @Test("press requires the element to be on top too: a covered element is not pressed")
    func pressCovered() async {
        env.hitRelation = { _ in .other }
        #expect(await perform(.press(1)) == .staleTarget)
        #expect(env.targets[1]!.pressCount == 0)
    }

    @Test("the press fallback click is hit-tested at the visible centre")
    func pressFallbackVisible() async {
        env.targets[1]!.pressResult = .unsupported
        env.clips[1] = rect(0, 0, 800, 110)
        #expect(await perform(.press(1)) == .ok)
        #expect(env.clicks == [CGPoint(x: 140, y: 105)])
        #expect(env.hitTests.allSatisfy { $0 == CGPoint(x: 140, y: 105) } && !env.hitTests.isEmpty)
    }

    @Test("an uncertain AXPress fails with a do-not-repeat message and no fallback click")
    func pressUncertain() async {
        env.targets[1]!.pressResult = .uncertain
        let outcome = await perform(.press(1))
        #expect(outcome == ActionPerformer.uncertainPress)
        if case .failed(let message) = outcome { #expect(message.hasPrefix("esito incerto: non ripetere")) }
        #expect(env.clicks.isEmpty)
    }

    @Test("a missing frame on re-read makes the element stale")
    func staleNoFrame() async {
        let node = FakeAXNode("AXButton", title: "Invia", frame: nil)
        #expect(ElementDescriber.describe(node) == nil)
    }

    @Test("element actions need a snapshot that contains the id")
    func missingSnapshotOrId() async {
        #expect(await perform(.press(1), snapshot: nil) == .failed("nessuna tabella elementi per #1"))
        #expect(await perform(.clickElement(99)) == .failed("elemento #99 non presente nella tabella"))
        #expect(env.sideEffectCount == 0)
    }

    // MARK: click

    @Test("click #N clicks the centre of the freshly read frame")
    func clickElement() async {
        env.targets[1]!.observed = ObservedElement(role: "AXButton", label: "Invia", frame: rect(110, 100, 80, 30), secure: false)
        #expect(await perform(.clickElement(1)) == .ok)
        #expect(env.clicks == [CGPoint(x: 150, y: 115)])
    }

    @Test("click #N fails when the element centre is on no display")
    func clickElementOffscreen() async {
        let offscreen = UIElement(id: 7, role: "AXButton", label: "Fuori", value: nil,
                                  frame: rect(5000, 5000, 10, 10), enabled: true, focused: false, secure: false)
        let snapshot = UISnapshot(appName: "Esempio", bundleID: "com.example.app", windowTitle: nil,
                                  elements: [offscreen], takenAt: Date())
        env.targets[7] = FakeTarget(from: offscreen)
        #expect(await perform(.clickElement(7), snapshot: snapshot) == .failed("elemento #7 fuori dagli schermi"))
        #expect(env.clicks.isEmpty)
    }

    @Test("click x y works on a secondary display")
    func clickPointSecondDisplay() async {
        #expect(await perform(.clickPoint(x: 2000, y: 500)) == .ok)
        #expect(env.clicks == [CGPoint(x: 2000, y: 500)])
    }

    @Test("click x y works on a display left of the main one (negative coordinates)")
    func clickPointNegative() async {
        env.displays = [rect(-1920, 0, 1920, 1080), rect(0, 0, 1512, 982)]
        #expect(await perform(.clickPoint(x: -100, y: 50)) == .ok)
        #expect(env.clicks == [CGPoint(x: -100, y: 50)])
    }

    @Test("click x y on no display fails without clicking")
    func clickPointNowhere() async {
        #expect(await perform(.clickPoint(x: -100, y: 50)) == .failed("punto -100,50 fuori dagli schermi"))
        #expect(await perform(.clickPoint(x: 100, y: 1000)) == .failed("punto 100,1000 fuori dagli schermi"))
        #expect(env.clicks.isEmpty)
    }

    // MARK: type

    @Test("type into a settable single-line field sets AXValue")
    func typeSetValue() async {
        #expect(await perform(.type(element: 2, text: "ciao")) == .ok)
        #expect(env.targets[2]!.focusCount == 1)
        #expect(env.targets[2]!.setValues == ["ciao"])
        #expect(env.typed.isEmpty)
    }

    @Test("type into a field whose value cannot be set uses keyboard events after focusing")
    func typeKeyboardFallback() async {
        env.targets[2]!.settable = false
        #expect(await perform(.type(element: 2, text: "ciao")) == .ok)
        #expect(env.targets[2]!.focusCount == 1)
        #expect(env.targets[2]!.setValues.isEmpty)
        #expect(env.typedText == "ciao")
    }

    @Test("type into a multi-line text area inserts with keyboard events, never replacing the value")
    func typeTextArea() async {
        #expect(await perform(.type(element: 4, text: "nuova riga")) == .ok)
        #expect(env.targets[4]!.setValues.isEmpty)
        #expect(env.typedText == "nuova riga")
    }

    @Test("if focusing fails, type clicks the element centre before typing")
    func typeFocusFallback() async {
        env.targets[4]!.focusSucceeds = false
        #expect(await perform(.type(element: 4, text: "x")) == .ok)
        #expect(env.clicks == [CGPoint(x: 400, y: 450)])
        #expect(env.typedText == "x")
    }

    @Test("AX focus that reports success without moving focus: click, then type once focus is on the target")
    func typeFocusDidNotMove() async {
        let env = self.env
        env.focusReport = { FocusReport(relation: env.clicks.isEmpty ? .other : .target, secure: false) }
        #expect(await perform(.type(element: 4, text: "x")) == .ok)
        #expect(env.clicks == [CGPoint(x: 400, y: 450)])
        #expect(env.typedText == "x")
    }

    @Test("keystrokes are not sent when focus never reaches the target")
    func typeFocusElsewhere() async {
        env.focusReport = { FocusReport(relation: .other, secure: false) }
        #expect(await perform(.type(element: 4, text: "x")) == .staleTarget)
        #expect(env.typed.isEmpty)
    }

    @Test("keystrokes are refused when the focused element is secure")
    func typeFocusSecure() async {
        env.focusReport = { FocusReport(relation: .other, secure: true) }
        #expect(await perform(.type(element: 4, text: "segreto")) == .failed("campo sicuro: digitazione rifiutata"))
        #expect(env.typed.isEmpty && env.clicks.isEmpty)
    }

    @Test("keystrokes are refused when focus cannot be read")
    func typeFocusUnknown() async {
        env.focusReport = { nil }
        #expect(await perform(.type(element: 4, text: "x")) == .failed("focus non verificabile su #4: digitazione annullata"))
        #expect(env.typed.isEmpty)
        // The field was clicked: something was done.
        #expect(env.clicks.count == 1 && !performer.lastFailureDidNothing)
    }

    @Test("keystrokes into #N are refused while secure keyboard input is active, before any focus or click")
    func typeElementSecureEventInput() async {
        env.secureInput = .secureEventInput
        #expect(await perform(.type(element: 4, text: "x")) == ActionPerformer.secureEventInputRefusal)
        #expect(env.sideEffectCount == 0)
        env.targets[4]!.focusSucceeds = false
        #expect(await perform(.type(element: 4, text: "x")) == ActionPerformer.secureEventInputRefusal)
        #expect(env.sideEffectCount == 0)
    }

    @Test("setting AXValue is refused too while secure keyboard input is on (nothing may run that Esc could not stop)")
    func typeSetValueDuringSecureInput() async {
        env.secureInput = .secureEventInput
        #expect(await perform(.type(element: 2, text: "ciao")) == ActionPerformer.secureEventInputRefusal)
        #expect(env.targets[2]!.setValues.isEmpty)
        #expect(env.sideEffectCount == 0)
    }

    @Test("the type fallback click is hit-tested; a covered element gets no click and no text")
    func typeFallbackCovered() async {
        env.targets[4]!.focusSucceeds = false
        env.hitRelation = { _ in .other }
        #expect(await perform(.type(element: 4, text: "x")) == .staleTarget)
        #expect(env.clicks.isEmpty && env.typed.isEmpty)
    }

    @Test("type into a secure element is refused with no side effect")
    func typeSecure() async {
        #expect(await perform(.type(element: 3, text: "hunter2")) == .failed("campo sicuro: digitazione rifiutata"))
        #expect(env.sideEffectCount == 0)
    }

    @Test("type into an element that turned secure is refused")
    func typeTurnedSecure() async {
        env.targets[2]!.observed = ObservedElement(role: "AXTextField", label: "Nome", frame: rect(100, 200, 200, 24), secure: true)
        #expect(await perform(.type(element: 2, text: "x")) == .failed("campo sicuro: digitazione rifiutata"))
        #expect(env.sideEffectCount == 0)
    }

    @Test("type into the focused field uses keyboard events")
    func typeFocused() async {
        #expect(await perform(.type(element: nil, text: "hello"), snapshot: nil) == .ok)
        #expect(env.typedText == "hello")
    }

    @Test("type into a focused secure field is refused")
    func typeFocusedSecure() async {
        env.secureInput = .focusedSecureField
        #expect(await perform(.type(element: nil, text: "hunter2")) == .failed("campo sicuro: digitazione rifiutata"))
        #expect(env.typed.isEmpty)
    }

    @Test("when secure keyboard input is active system-wide, the refusal says so")
    func typeSecureEventInput() async {
        env.secureInput = .secureEventInput
        let outcome = await perform(.type(element: nil, text: "x"))
        #expect(outcome == ActionPerformer.secureEventInputRefusal)
        if case .failed(let message) = outcome { #expect(message.contains("inserimento sicuro attivo")) }
        #expect(env.typed.isEmpty)
    }

    // MARK: key

    @Test("key posts the mapped key code with its modifiers")
    func key() async {
        #expect(await perform(.key(KeyChord(modifiers: [.cmd, .shift], key: "s")), snapshot: nil) == .ok)
        #expect(env.keys == [PostedKey(code: 0x01, modifiers: [.cmd, .shift])])
    }

    @Test("characters that need shift or option on the current layout get those modifiers added")
    func keyLayoutModifiers() async {
        // Italian layout: "[" is option+è, "]" is option++, "=" is shift+0.
        env.commandLayout = ["[": LayoutKey(code: 0x21, modifiers: [.alt]), "]": LayoutKey(code: 0x1E, modifiers: [.alt]),
                             "=": LayoutKey(code: 0x1D, modifiers: [.shift])]
        #expect(await perform(.key(KeyChord(modifiers: [.cmd], key: "["))) == .ok)
        #expect(await perform(.key(KeyChord(modifiers: [.cmd], key: "]"))) == .ok)
        #expect(await perform(.key(KeyChord(modifiers: [.cmd, .shift], key: "="))) == .ok)
        #expect(env.keys == [PostedKey(code: 0x21, modifiers: [.cmd, .alt]), PostedKey(code: 0x1E, modifiers: [.cmd, .alt]),
                             PostedKey(code: 0x1D, modifiers: [.cmd, .shift])])
    }

    @Test("chords holding cmd are looked up in the layout's Command layer")
    func keyCommandLayer() async {
        // Dvorak – QWERTY ⌘: "s" is the physical ; key, but with cmd held the physical S key types "s".
        env.layout = ["s": LayoutKey(code: 0x29, modifiers: [])]
        env.commandLayout = ["s": LayoutKey(code: 0x01, modifiers: [])]
        #expect(await perform(.key(KeyChord(modifiers: [.cmd], key: "s"))) == .ok)
        #expect(await perform(.key(KeyChord(modifiers: [.ctrl], key: "s"))) == .ok)
        #expect(env.keys == [PostedKey(code: 0x01, modifiers: [.cmd]), PostedKey(code: 0x29, modifiers: [.ctrl])])
        #expect(env.layoutRequests.map(\.1) == [[.cmd], []])
    }

    @Test("single characters follow the current keyboard layout when it has them")
    func keyLayout() async {
        env.commandLayout = ["+": LayoutKey(code: 0x1E, modifiers: []), "-": LayoutKey(code: 0x2C, modifiers: [])]
        #expect(await perform(.key(KeyChord(modifiers: [.cmd], key: "+"))) == .ok)
        #expect(await perform(.key(KeyChord(modifiers: [.cmd], key: "-"))) == .ok)
        #expect(await perform(.key(KeyChord(modifiers: [.cmd], key: "return"))) == .ok)
        #expect(env.keys.map(\.code) == [0x1E, 0x2C, 0x24])
    }

    @Test("an unknown key fails without posting")
    func unknownKey() async {
        #expect(await perform(.key(KeyChord(modifiers: [.cmd], key: "banana"))) == .failed("tasto sconosciuto: banana"))
        #expect(env.keys.isEmpty)
    }

    // MARK: scroll

    @Test("scroll down n posts n notches at the cursor when it is over the focused window")
    func scrollDown() async {
        env.cursor = CGPoint(x: 50, y: 50)
        #expect(await perform(.scroll(.down, amount: 3)) == .ok)
        #expect(env.scrolls == Array(repeating: PostedScroll(deltaX: 0, deltaY: -80, point: CGPoint(x: 50, y: 50)), count: 3))
    }

    @Test("scroll targets the focused window centre when the cursor is elsewhere")
    func scrollWindowCentre() async {
        env.cursor = CGPoint(x: 1000, y: 900)
        #expect(await perform(.scroll(.right, amount: 2)) == .ok)
        #expect(env.scrolls == Array(repeating: PostedScroll(deltaX: -80, deltaY: 0, point: CGPoint(x: 400, y: 300)), count: 2))
    }

    @Test("scroll up and left use positive deltas")
    func scrollUpLeft() async {
        _ = await perform(.scroll(.up, amount: 1))
        _ = await perform(.scroll(.left, amount: 1))
        #expect(env.scrolls.map { [$0.deltaX, $0.deltaY] } == [[0, 80], [80, 0]])
    }

    @Test("scroll amount must be positive and is capped at 50 notches")
    func scrollBounds() async {
        #expect(await perform(.scroll(.down, amount: 0)) == .failed("quantità di scorrimento non valida: 0"))
        #expect(env.scrolls.isEmpty)
        #expect(await perform(.scroll(.down, amount: 500)) == .ok)
        #expect(env.scrolls.count == 50)
    }

    // MARK: permission

    @Test("without permission to post events, input actions fail with a clear message and do nothing",
          arguments: [Action.clickPoint(x: 10, y: 10), .clickElement(1), .type(element: nil, text: "x"),
                      .type(element: 4, text: "x"), .key(KeyChord(modifiers: [.cmd], key: "s")), .scroll(.down, amount: 1)])
    func noPostingPermission(action: Action) async {
        env.postingAllowed = false
        #expect(await perform(action) == .failed("permesso Accessibilità mancante: impossibile inviare eventi"))
        #expect(env.clicks.isEmpty && env.typed.isEmpty && env.keys.isEmpty && env.scrolls.isEmpty)
    }

    @Test("AX-only actions do not need permission to post events")
    func axOnlyActions() async {
        env.postingAllowed = false
        #expect(await perform(.press(1)) == .ok)
        #expect(await perform(.type(element: 2, text: "ciao")) == .ok)
        #expect(env.targets[2]!.setValues == ["ciao"])
    }

    // MARK: Failures

    @Test("Which failures did nothing: the caller may then try another way; anything uncertain is not said to be one of them")
    func didNothing() async {
        #expect(await perform(.key(KeyChord(modifiers: [], key: "pippo"))) == .failed("tasto sconosciuto: pippo") && performer.lastFailureDidNothing)
        #expect(await perform(.clickPoint(x: 90_000, y: 10)) == .failed("punto 90000,10 fuori dagli schermi") && performer.lastFailureDidNothing)
        #expect(await perform(.press(99)) == .failed("elemento #99 non presente nella tabella") && performer.lastFailureDidNothing)
        #expect(await perform(.wait(ms: 1)) == .ok && !performer.lastFailureDidNothing)
        env.targets[1]!.pressResult = .uncertain
        #expect(await perform(.press(1)) == ActionPerformer.uncertainPress && !performer.lastFailureDidNothing)
        env.postingAllowed = false
        #expect(await perform(.key(KeyChord(modifiers: [], key: "return"))) == ActionPerformer.noPostingPermission && !performer.lastFailureDidNothing)
    }

    // MARK: open

    static let apps = [
        AppCandidate(names: ["Safari"], url: URL(fileURLWithPath: "/Applications/Safari.app"), bundleID: "com.apple.Safari", isRunning: false),
        AppCandidate(names: ["Google Chrome"], url: URL(fileURLWithPath: "/Applications/Google Chrome.app"), bundleID: "com.google.Chrome", isRunning: true),
    ]

    @Test("open resolves the app by normalized name and activates it")
    func openApp() async {
        env.apps = Self.apps
        #expect(await perform(.open(app: "safari")) == .ok)
        #expect(await perform(.open(app: "Chrome")) == .ok)
        #expect(env.activated.map(\.bundleID) == ["com.apple.Safari", "com.google.Chrome"])
    }

    @Test("open of an unknown app fails without activating anything")
    func openUnknown() async {
        env.apps = Self.apps
        #expect(await perform(.open(app: "Pippo")) == .failed("app non trovata: Pippo"))
        #expect(env.activated.isEmpty)
    }

    @Test("open reports a failed launch")
    func openFails() async {
        env.apps = Self.apps
        env.activationSucceeds = false
        #expect(await perform(.open(app: "Safari")) == .failed("impossibile aprire: Safari"))
    }

    /// Never answers, and takes no notice of a cancellation.
    private static let never: @Sendable () async -> Void = { await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in } }

    @Test("An app that never answers does not hold the turn: after the limit it failed, or it is open after all if it is in front", arguments: [false, true])
    func openHangs(inFront: Bool) async {
        env.apps = Self.apps
        env.onActivate = Self.never
        if inFront { env.frontmost = FrontmostApp(name: "Safari", bundleID: "com.apple.Safari", pid: 77) }
        let performer = ActionPerformer(environment: env, openLimitMs: 40)
        let outcome = await performer.perform(.open(app: "Safari"), snapshot: nil)
        #expect(outcome == (inFront ? .ok : .failed("Safari non risponde")))
    }

    @Test("A stop while an app is being opened does not wait for the app")
    func openCancelled() async {
        env.apps = Self.apps
        env.onActivate = Self.never
        let performer = ActionPerformer(environment: env, openLimitMs: 60_000)
        let opening = Task { await performer.perform(.open(app: "Safari"), snapshot: nil) }
        while env.activated.isEmpty { await Task.yield() }
        opening.cancel()
        #expect(await opening.value == .failed("apertura interrotta: Safari"))
    }

    // MARK: wait and turn-level verbs

    @Test("wait sleeps, capped at 5000 ms", arguments: [(300, 300), (10_000, 5000), (-5, 0)])
    func wait(requested: Int, slept: Int) async {
        #expect(await perform(.wait(ms: requested)) == .ok)
        #expect(env.sleeps == [slept])
    }

    @Test("say, ask, escalate and done succeed with no side effects",
          arguments: [Action.say("fatto"), .ask("quale file?"), .escalate, .done])
    func noEffect(action: Action) async {
        #expect(await perform(action) == .ok)
        #expect(env.sideEffectCount == 0)
    }
}

@Suite("ScrollTarget")
struct ScrollTargetTests {
    @Test("cursor inside the window is kept")
    func inside() {
        #expect(ScrollTarget.location(cursor: CGPoint(x: 10, y: 10), windowFrame: rect(0, 0, 100, 100)) == CGPoint(x: 10, y: 10))
    }

    @Test("cursor outside the window moves the scroll to the window centre")
    func outside() {
        #expect(ScrollTarget.location(cursor: CGPoint(x: 500, y: 10), windowFrame: rect(0, 0, 100, 100)) == CGPoint(x: 50, y: 50))
        #expect(ScrollTarget.location(cursor: nil, windowFrame: rect(-200, 0, 100, 100)) == CGPoint(x: -150, y: 50))
    }

    @Test("without a window frame the system default (cursor) is used")
    func noWindow() {
        #expect(ScrollTarget.location(cursor: CGPoint(x: 1, y: 2), windowFrame: nil) == nil)
    }
}

@Suite("TargetAncestry")
struct TargetAncestryTests {
    final class Node {
        let parent: Node?
        init(_ parent: Node? = nil) { self.parent = parent }
    }

    func relation(_ hit: Node, _ target: Node, maxLevels: Int = TargetAncestry.maxLevels) -> TargetRelation {
        TargetAncestry.relation(of: hit, to: target, maxLevels: maxLevels, parent: { $0.parent }, same: { $0 === $1 })
    }

    @Test("the target itself and its descendants count as the target")
    func descendant() {
        let window = Node()
        let cell = Node(window)
        let text = Node(Node(cell))
        #expect(relation(cell, cell) == .target)
        #expect(relation(text, cell) == .target)
    }

    @Test("an ancestor, a sibling or another app's element is something else")
    func other() {
        let window = Node()
        let cell = Node(window)
        let sibling = Node(window)
        #expect(relation(window, cell) == .other)
        #expect(relation(sibling, cell) == .other)
        #expect(relation(Node(), cell) == .other)
    }

    @Test("the walk up is bounded")
    func bounded() {
        let target = Node()
        var deep = Node(target)
        for _ in 0..<5 { deep = Node(deep) }
        #expect(relation(deep, target, maxLevels: 6) == .target)
        #expect(relation(deep, target, maxLevels: 5) == .other)
    }
}


@Suite("FrontmostReader")
struct FrontmostReaderTests {
    static let app = FrontmostApp(name: "Esempio", bundleID: "com.example.app", pid: 100)

    @Test("the snapshot falls back to NSWorkspace when Accessibility cannot answer")
    func snapshotFallback() {
        let reader = FrontmostReader(accessibility: { nil }, workspace: { Self.app })
        #expect(reader.forSnapshot() == Self.app)
    }

    @Test("an app whose windows are all in the Dock: Accessibility names no app, NSWorkspace's counts once the app itself says it is in front")
    func confirmedByTheApp() {
        func reader(_ says: Bool) -> FrontmostReader {
            FrontmostReader(accessibility: { nil }, workspace: { Self.app }, saysItIsInFront: { $0 == Self.app.pid && says })
        }
        #expect(reader(true).forStaleCheck() == Self.app)
        #expect(reader(false).forStaleCheck() == nil)
        let live = FrontmostApp(name: "Altro", bundleID: "com.other.app", pid: 7)
        #expect(FrontmostReader(accessibility: { live }, workspace: { Self.app }, saysItIsInFront: { _ in true }).forStaleCheck() == live)
    }

    @Test("the stale check never uses the NSWorkspace value alone")
    func staleCheckLiveOnly() {
        let reader = FrontmostReader(accessibility: { nil }, workspace: { Self.app })
        #expect(reader.forStaleCheck() == nil)
        let live = FrontmostApp(name: "Altro", bundleID: "com.other.app", pid: 7)
        let both = FrontmostReader(accessibility: { live }, workspace: { Self.app })
        #expect(both.forStaleCheck() == live)
        #expect(both.forSnapshot() == live)
    }
}
