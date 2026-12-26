// OnlySkyKit — a dictation outlives a settings change (`Session+DictationMode`), as the alerts do: the session that ends hands it over to the one that takes
// its place, which looks at the field with its own gate before it writes a word. In Guide, or with no session to go on in, it ends and says so; whoever was
// dictating may be speaking on, so for `afterCutSeconds` what is said without OnlySky's name is no order. In memory only.
import Foundation
import OnlySkyContract
import OnlySkyCore

/// The dictation of a session that is ending, for the next one alone.
struct KeptDictation: Sendable {
    var going: DictationState?
    /// It ends in the session before: not allowed in the next one.
    var wasCut = false
    let drafts: [DictatedDraft]
    let lastDraft: Int
    let traces: [DictatedTrace]
}

extension Session {
    private static let afterCutSeconds: TimeInterval = 10

    /// Under the lock (`handOver(to:)`).
    func handOverDictation(_ state: inout Shared, to mode: ExecutionMode) -> KeptDictation? {
        guard !state.stopped else { return nil }
        var kept = KeptDictation(drafts: state.dictated, lastDraft: state.dictatedDrafts, traces: state.dictatedTraces)
        guard var dictation = state.dictation else { return kept }
        guard mode == .act else {
            kept.wasCut = true
            return kept
        }
        dictation.writing?.cancel()
        dictation.watch?.cancel()
        state.dictation = nil
        emit(.dictation(nil))
        (dictation.writing, dictation.watch) = (nil, nil)
        // Stopped halfway, a sentence may be there and not be known.
        dictation.isUnsure = true
        dictation.needsMicrophone = dictation.startedListening
        kept.going = dictation
        return kept
    }

    func keepDictation(_ kept: KeptDictation) {
        let now = timing.now()
        let id = shared.withLock { state -> Int? in
            guard !state.stopped else { return nil }
            state.dictated = kept.drafts + state.dictated
            state.dictatedDrafts = max(state.dictatedDrafts, kept.lastDraft)
            state.dictatedTraces = kept.traces + state.dictatedTraces
            if kept.wasCut { state.dictationCutAt = now }
            guard mode == .act, state.dictation == nil, var dictation = kept.going else { return nil }
            dictation.lastHeardAt = now
            state.dictations = max(state.dictations, dictation.id)
            state.dictation = dictation
            emit(.dictation(""))
            return dictation.id
        }
        if let id { watchDictation(id) }
    }

    /// The microphone it had opened by itself, once the new session's voice is ready. False: it cannot be.
    func dictationHasMicrophone(_ id: Int) async -> Bool {
        let voice = shared.withLock { state -> VoiceStatus? in
            guard state.dictation?.id == id, state.dictation?.needsMicrophone == true else { return nil }
            if state.voice != .preparing { state.dictation?.needsMicrophone = false }
            return state.voice
        }
        guard let voice, voice != .preparing else { return true }
        guard case .missing(let why) = await microphoneForDictation() else { return true }
        endDictation(.failed(why))
        return false
    }

    /// The dictation was cut short a moment ago: neither an order nor a text any more.
    func followsCutDictation(_ text: String) -> Bool {
        guard let cut = shared.withLock({ $0.dictationCutAt }), timing.now().timeIntervalSince(cut) < Self.afterCutSeconds else { return false }
        return !DictationPhrases.isRequest(text) && DictationPhrases.opening(text) == nil
    }
}
