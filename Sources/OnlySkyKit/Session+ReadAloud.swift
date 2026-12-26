// OnlySkyKit — a text read aloud because the owner asked for it («leggimelo ad alta voce»), whether replies are spoken or not.
//
// The microphone is off while the voice speaks, as for a spoken reply, or it would hear itself; so the text is read a passage at a time, and between one
// and the next it listens: «basta», or anything else said to OnlySky, ends the reading like every other speech (`stopSpeech`). What rings meanwhile
// (`Session+Ring`) sounds there too.
import Foundation
import OnlySkyCore

extension Session {
    func readAloud(_ text: String) {
        stopSpeech()
        let passages = ReadingPassages.split(text)
        guard !passages.isEmpty else { return }
        shared.withLock { state in
            guard !state.stopped else { return }
            state.readings += 1
            let id = state.readings
            state.reading = (id, Task { [weak self] in
                for (index, passage) in passages.enumerated() {
                    guard let self, isReading(id) else { return }
                    await voice(passage) { [weak self] in self?.isReading(id) == true }.value
                    if index < passages.count - 1 { await hearBetweenPassages(id) }
                }
                self?.shared.withLock { if $0.reading?.id == id { $0.reading = nil } }
            })
        }
    }

    private func isReading(_ id: Int) -> Bool { shared.withLock { $0.reading?.id == id } }

    /// Long enough for a word to begin; what has begun is heard to its end.
    private func hearBetweenPassages(_ id: Int) async {
        // In real time, like the ring itself, which waits for nobody longer than a quarter of a minute.
        while isReading(id), isRingDue { try? await Task.sleep(for: .milliseconds(timing.ringPollMs)) }
        guard shared.withLock({ $0.openMic.isActive }) else { return }
        await timing.sleep(timing.readingPauseMs)
        for _ in 0..<max(1, timing.readingPauseMaxMs / max(1, timing.readingPausePollMs)) {
            guard isReading(id), deps.continuousListener?.openSegmentID != nil || shared.withLock({ $0.openMic.processing }) else { return }
            await timing.sleep(timing.readingPausePollMs)
        }
    }
}

enum ReadingPassages {
    /// In characters: about twenty seconds of voice.
    static let length = 300

    /// Whole sentences, as many as fit; a longer one is cut between two words.
    static func split(_ text: String) -> [String] {
        var passages: [String] = []
        var open = ""
        func close() {
            if open.contains(where: { $0.isLetter || $0.isNumber }) { passages.append(open) }
            open = ""
        }
        func add(_ words: some StringProtocol) {
            if !open.isEmpty, open.count + 1 + words.count > length { close() }
            open += (open.isEmpty ? "" : " ") + words
        }
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in
            let words = (sentence ?? "").split(whereSeparator: \.isWhitespace)
            let whole = words.joined(separator: " ")
            if whole.isEmpty { return }
            if whole.count <= length { add(whole) } else { words.forEach { add($0) } }
        }
        close()
        return passages
    }
}
