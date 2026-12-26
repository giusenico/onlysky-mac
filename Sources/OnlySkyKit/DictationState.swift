// OnlySkyKit — what the session keeps of a dictation that goes on (`Session+DictationMode`): where it writes, what it has written, what is
// still to write. In memory only: nothing of it is journaled, logged or saved.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform

struct DictationState {
    let id: Int
    let field: DictationField
    var text: DictatedText
    /// Sentences heard and not yet written.
    var waiting: [[DictatedPiece]] = []
    /// The owner's hands, or a turn, may have moved the cursor or changed the text since the field was last looked at.
    var isUnsure = false
    /// Another app seems to be in front.
    var needsLook = false
    /// The microphone was off: the dictation switched it on, and gives it back.
    var startedListening = false
    /// Taken over from the session before, whose microphone it had switched on (`Session+KeptDictation`).
    var needsMicrophone = false
    var lastHeardAt: Date
    /// One sentence at a time.
    var writing: Task<Void, Never>?
    var watch: Task<Void, Never>?
    /// Which of the drafts of `Shared.dictated` it is writing.
    var draft: Int

    var hasWork: Bool { !waiting.isEmpty || isUnsure || needsLook }
}

/// The field a dictation began in.
struct DictationField {
    let bundleID: String
    let place: FieldPlace
    /// `FocusedField.identity`, where the app tells it: a field that scrolled is still the same.
    let identity: Int?
    let host: String?
    private let title: String

    init(_ table: UISnapshot, field: UIElement?, identity: Int?) {
        (bundleID, host) = (table.bundleID, table.pageHost)
        place = FieldPlace(table, field: field)
        self.identity = identity
        title = Self.document(in: table.windowTitle ?? "")
    }

    /// A page may draw its field anew. Known to be another one, in the same place, it is the same only in the same document.
    func isSame(as now: DictationField) -> Bool {
        if identity != nil, identity == now.identity { return bundleID == now.bundleID }
        guard place.isSame(as: now.place) else { return false }
        return identity == nil || now.identity == nil || host == now.host && title == now.title
    }

    /// Without what a title says of its document: «•» and «— Modificato», changed; «(2)» before it, unread.
    static func document(in title: String) -> String {
        title.replacingOccurrences(of: changedOrUnread, with: "", options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: .whitespaces)
    }
    static func isSameDocument(_ title: String?, _ other: String?) -> Bool {
        title == other || title.map(document) == other.map(document)
    }

    private static let changedOrUnread = #"^\s*(?:(?:[•●*]|\(\d+\+?\)|\[\d+\+?\])\s*)+|\s*(?:[•●*]|[—–-]\s*(?:modificat[oa]|edited|modified))(?=\s*$|\s+[—–-]\s)"#
}

/// A text dictated and, as far as is known, not sent.
struct DictatedDraft {
    let id: Int
    var draft: Draft
    let place: FieldPlace
}

/// Why a dictation ended.
enum DictationEnd: Equatable {
    /// «Fine dettatura».
    case said
    case silence
    case anotherApp(String)
    case anotherField
    /// The gate does not let it write there any more.
    case refused(DictationRefusal, app: String)
    case password
    case locked
    /// The screen could not be read, more than once.
    case unreadable
    /// The settings changed, and with the new ones it does not go on.
    case settings
    /// It was taken away while listening.
    case noMicrophone
    /// The microphone cannot be opened, or writing did not work: why.
    case failed(String)
    /// Everything was stopped, or something else took its place: that says so by itself.
    case stopped

    /// Not by the owner's word or hand on OnlySky: they may be speaking on, and not be looking.
    var isByItself: Bool {
        switch self {
        case .said, .stopped, .settings: false
        case .silence, .anotherApp, .anotherField, .refused, .password, .locked, .unreadable, .noMicrophone, .failed: true
        }
    }
}
