// OnlySkyCore — a text that takes the place of the owner's own, selected in a field, as they asked («accorcialo»): it goes where a text of theirs
// was, sends nothing and «annulla» undoes it, so nobody is asked and no model judges it.
import Foundation
import OnlySkyContract

extension SafetyGate {
    /// Nil: judged like any other text. So is one much longer than what was there (whatever wrote it did more than it was asked), and all that is
    /// written where it may be run.
    public func decideReplacement(of original: String, with text: String, target: UIElement?, context: GateContext) async -> GateDecision? {
        guard text.count <= max(3 * original.count, Self.shortReplacement), !SafetyLexicon.isTerminal(context, target: target),
              !SafetyPolicy.matches(context.bundleID, anyOf: policy.launcherBundleIDs.union(policy.sensitiveBundleIDs)) else { return nil }
        // An address the owner had there is theirs: it is no new one.
        let addresses = SafetyLexicon.addresses(in: original).map(\.text)
        let context = GateContext(
            utterance: ([context.utterance] + addresses).joined(separator: " "), appName: context.appName, bundleID: context.bundleID,
            hasLaterWords: context.hasLaterWords, holdsDraft: context.holdsDraft, pageHost: context.pageHost, choosesFile: context.choosesFile, windowTitle: context.windowTitle
        )
        return await SafetyGate(policy: policy).decide(.type(element: nil, text: text), target: target, context: context)
    }

    /// «Ok» in another language is easily three times as long.
    private static let shortReplacement = 60

    // MARK: - Where it may be typed at all

    /// Why a new text is only shown: typed over the old one, something of the owner's would be gone.
    public enum OwnTextObstacle: Equatable, Sendable {
        /// A picture, an attachment, the box of a list, somebody named in a chat.
        case object
        /// Lines or tabs that the app would indent, number, or take for other cells.
        case layout
    }

    /// `isInCell`: the field stands in a cell of a table.
    public func obstacle(to text: String, over original: String, in context: GateContext, isInCell: Bool) -> OwnTextObstacle? {
        let isChat = policy.isMessaging(bundleID: context.bundleID) || SafetyLexicon.isChatHost(context.pageHost)
        if SelectedTextWork.holdsObject(original) || SelectedTextWork.holdsObject(text) || isChat && SelectedTextWork.namesSomebody(original) { return .object }
        guard !SafetyPolicy.matches(context.bundleID, anyOf: Self.modalBundleIDs), SelectedTextWork.isPlain(original), SelectedTextWork.isPlain(text) else { return .layout }
        let isCode = SafetyPolicy.matches(context.bundleID, anyOf: Self.codeBundleIDs) || SafetyLexicon.isHost(context.pageHost, among: Self.codeHosts)
        // Some of them give Accessibility only the two ends of a long selection.
        if isCode, original.count > Self.longestLineOfCode { return .layout }
        guard original.contains(where: \.isNewline) || text.contains(where: \.isNewline) else { return nil }
        let isSheet = isInCell || SafetyPolicy.matches(context.bundleID, anyOf: Self.sheetBundleIDs) || SafetyLexicon.isHost(context.pageHost, among: Self.sheetHosts)
        return isCode || isSheet ? .layout : nil
    }

    /// Whether all of the focused field may be selected and typed again when nothing in it is: only where it holds one short plain text (a chat's box,
    /// a line, a page's form). In anything made to write in, in an app nobody knows, or where there is more than `text` in it, the owner says which part;
    /// and so on a page for several lines: they may have bold that Accessibility does not tell.
    public func isPlainField(_ target: UIElement?, holding text: String, andElements holdsElements: Bool = false, context: GateContext) -> Bool {
        guard !holdsElements, dictationRefusal(into: target, context: context) == nil, let target, target.role != "AXComboBox", !Self.isSearchField(target), !Self.isAddressBar(named: target.label),
              !SafetyPolicy.matches(context.bundleID, anyOf: SafetyLexicon.writingBundleIDs.union(Self.codeBundleIDs)), !SafetyLexicon.isDocumentHost(context.pageHost),
              !SafetyLexicon.isHost(context.pageHost, among: Self.codeHosts.union(Self.sheetHosts).union(Self.editorHosts)) else { return false }
        if policy.isMessaging(bundleID: context.bundleID) || SafetyLexicon.isChatHost(context.pageHost) || Self.oneLineRoles.contains(target.role) { return true }
        return context.pageHost != nil && !text.trimmingCharacters(in: .whitespacesAndNewlines).contains(where: \.isNewline) && !SafetyLexicon.isMailHost(context.pageHost) && !SafetyPolicy.matches(context.bundleID, anyOf: policy.mailBundleIDs)
    }

    /// Letters are commands there.
    private static let modalBundleIDs: Set<String> = ["org.vim.MacVim", "com.qvacua.VimR", "com.neovide.neovide", "org.gnu.Emacs"]
    private static let longestLineOfCode = 400
    /// They begin a new line under the last one, and close what is opened.
    private static let codeBundleIDs = SafetyLexicon.editorBundleIDs.union([
        "com.apple.dt.Xcode", "com.apple.ScriptEditor2", "com.sublimetext", "com.barebones.bbedit", "com.coteditor.CotEditor", "com.macromates.TextMate", "org.vim.MacVim",
        "org.gnu.Emacs", "com.apple.dt.playgrounds", "com.apple.Playgrounds", "cc.arduino.IDE2", "com.mathworks.matlab", "org.rstudio.RStudio", "com.tinyapp.TablePlus",
    ])
    private static let codeHosts: Set<String> = [
        "colab.research.google.com", "kaggle.com", "overleaf.com", "localhost", "127.0.0.1", "github.com", "github.dev", "gitlab.com", "bitbucket.org", "vscode.dev", "codepen.io", "jsfiddle.net", "replit.com", "stackblitz.com",
        "codesandbox.io", "script.google.com", "leetcode.com",
    ]
    /// A document and a sheet of Google's or Microsoft's have the same address.
    private static let sheetBundleIDs: Set<String> = ["com.microsoft.Excel", "com.apple.iWork.Numbers", "com.apple.Numbers", "org.libreoffice.script", "org.openoffice.script"]
    private static let sheetHosts: Set<String> = ["docs.google.com", "sheets.google.com", "officeapps.live.com", "sharepoint.com", "excel.cloud.microsoft", "airtable.com", "smartsheet.com"]
    /// Pages to write in, with pictures, links and blocks that Accessibility does not tell.
    private static let editorHosts: Set<String> = [
        "medium.com", "substack.com", "wordpress.com", "ghost.io", "blogger.com", "tumblr.com", "wix.com", "squarespace.com", "webflow.com", "sites.google.com", "keep.google.com",
        "atlassian.net", "coda.io", "quip.com", "paper.dropbox.com", "evernote.com", "onenote.com", "craft.do", "clickup.com", "monday.com", "asana.com", "trello.com", "linear.app",
        "basecamp.com", "figma.com", "canva.com", "miro.com", "mailchimp.com", "hackmd.io", "word.cloud.microsoft", "gitbook.com", "icloud.com",
    ]
}
