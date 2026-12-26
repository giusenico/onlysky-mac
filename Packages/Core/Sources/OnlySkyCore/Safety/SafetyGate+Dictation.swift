// OnlySkyCore — where a dictation («inizia a dettare») may write all that is heard with nobody asked again.
//
// It is refused where what is written is run or is a secret: terminals, launchers, password fields, excluded apps; and with no text field to
// write in, where every letter would be a shortcut. In a chat it only writes: its line breaks are never the key that sends (`SafetyGate+LineBreak`).
import OnlySkyContract

public enum DictationRefusal: Equatable, Sendable {
    case excludedApp, password, terminal, launcher, noField
}

extension SafetyGate {
    /// `target`: the element that has the focus. Nil: dictation may write there; each text is still judged like any other `type`.
    public func dictationRefusal(into target: UIElement?, context: GateContext) -> DictationRefusal? {
        if policy.isExcluded(bundleID: context.bundleID) { return .excludedApp }
        if SafetyPolicy.matches(context.bundleID, anyOf: policy.launcherBundleIDs) { return .launcher }
        if SafetyLexicon.isTerminal(context, target: target) { return .terminal }
        guard let target else { return .noField }
        if target.secure || ElementRoles.canonical(target.role) == "securetextfield" { return .password }
        // An editor that draws its own page says only where the page is.
        let isPage = SafetyLexicon.isDocumentHost(context.pageHost) && ["AXWebArea", "AXGroup"].contains(target.role)
        return SafetyLexicon.isTextInput(target) || isPage ? nil : .noField
    }
}
