// OnlySkyCore — the gate's rules for the gestures that last: strokes, press and hold, held keys, and drags that end in another app.
import Foundation
import OnlySkyContract

extension SafetyGate {
    /// A stroke is a drag that takes its own way: its two ends decide. With one point it is a click that lasts.
    func strokeDecision(
        _ points: [StrokePoint], modifiers: Set<Modifier>, target: UIElement?, dropTarget: GateDropTarget?, context: GateContext
    ) -> Deterministic {
        guard let first = points.first, let last = points.last else {
            return .decided(.deny(.dropTargetMissing, tr("gesto senza punti", "gesture with no points")))
        }
        guard points.count > 1 else {
            return deterministic(.pointerClick(x: first.x, y: first.y, button: .left, count: 1, modifiers: modifiers), target: target, context: context)
        }
        // A line drawn where nothing is described, to where nothing is, carries nothing: that its window is called «Rete» or «Cestino» says
        // nothing of it. In the Finder everything is a file.
        let isDrawn = target == nil && dropTarget.map { $0.element == nil && isFront($0.bundleID, context) } == true
            && context.bundleID.caseInsensitiveCompare("com.apple.finder") != .orderedSame
        let end = isDrawn ? dropTarget.map { GateDropTarget(element: nil, appName: $0.appName, bundleID: $0.bundleID) } : dropTarget
        return dragDecision(.drag(fromX: first.x, fromY: first.y, toX: last.x, toY: last.y, modifiers: modifiers),
                            target: target, dropTarget: end, context: context)
    }

    private func isFront(_ bundleID: String?, _ context: GateContext) -> Bool {
        bundleID.map { SafetyPolicy.matches($0, anyOf: [context.bundleID]) } ?? true
    }

    /// A held key is the same key pressed many times over, and how many nobody knows: what one press would ask about, and what sends,
    /// deletes, closes or runs a command, is refused rather than asked. A single press is there for it.
    func heldKeyDecision(_ raw: KeyChord, target: UIElement?, context: GateContext) -> Deterministic {
        let once = deterministic(.key(raw), target: target, context: context)
        if case .decided(let decision) = once, case .deny = decision.verdict { return once }
        let chord = Self.canonical(raw)
        guard case .undecided = once, !Self.isNeverHeld(chord), !commandsMail(chord, target: target, context: context) else {
            let name = ActionParser.renderChord(chord)
            return .decided(.deny(.heldKey, tr("\(name) non si tiene premuto: si ripeterebbe", "\(name) is not held down: it would repeat")))
        }
        // What the decider would be asked about once, it is asked about now.
        return once
    }

    private static let neverHeld: Set<String> = ["return", "delete", "forwarddelete", "escape"]
    private static let zoomKeys: Set<String> = ["+", "-", "="]

    /// Of the shortcuts only zoom may repeat.
    private static func isNeverHeld(_ chord: KeyChord) -> Bool {
        neverHeld.contains(chord.key) || (!chord.modifiers.isDisjoint(with: [.cmd, .ctrl]) && !zoomKeys.contains(chord.key))
    }

    /// Where one is not writing, a letter archives or deletes the message it finds, then the next.
    private func commandsMail(_ chord: KeyChord, target: UIElement?, context: GateContext) -> Bool {
        guard chord.key.count == 1, !(target.map(SafetyLexicon.isTextInput) ?? false) else { return false }
        return SafetyPolicy.matches(context.bundleID, anyOf: policy.mailBundleIDs) || SafetyLexicon.isMailHost(context.pageHost)
    }

    /// The page or the chat of another app that a drop would hand something to, as the Open panel does. A mail is not among them: what is
    /// attached to it stays here until it is sent, and that asks.
    func handsOver(to drop: GateDropTarget, from context: GateContext) -> String? {
        guard let bundleID = drop.bundleID, !SafetyPolicy.matches(bundleID, anyOf: [context.bundleID]),
              isBrowser(bundleID) || policy.isMessaging(bundleID: bundleID) else { return nil }
        return drop.appName ?? bundleID
    }

    /// What is dropped on an app of the Dock is opened with it: a terminal runs it, and a file that can run may be run by any.
    /// `names`: what may say which file it is, as for a double click (`openedExecutable`): a list of the Finder has it in the value.
    static func openedInTheDock(_ names: [String?], on drop: GateDropTarget) -> (name: String, app: String)? {
        guard let item = drop.element, SafetyLexicon.isDockItem(item, bundleID: drop.bundleID ?? "") else { return nil }
        let names = names.compactMap { $0 }.filter { !$0.isEmpty }
        let runs = names.first { SafetyLexicon.executableExtension(of: $0) != nil }
        guard let name = runs ?? (SafetyPolicy.isTerminalApp(bundleID: "", appName: item.label) ? names.first ?? "" : nil) else { return nil }
        return (SafetyLexicon.displayText(name), SafetyLexicon.displayText(item.label))
    }
}
