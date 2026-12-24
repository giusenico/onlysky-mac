// OnlySkyAppCore — learning the owner's voice: the window's model. One sentence to read at a time; Kit hears it and says
// whether it will do, and the next one shows by itself. A refused one gives way to another, with Kit's reason above it.
//
// Closing the window in any way (`end()`) ends it in Kit; the voice known before stays until a new one is complete (Kit). What
// is heard never reaches the app: only how many sentences are in, and why one is not.
import Combine
import Foundation
import OnlySkyContract
import OnlySkyKit

@MainActor
public final class VoiceEnrolmentModel: ObservableObject {
    public enum Phase: Equatable, Sendable {
        /// Kit is opening the microphone.
        case starting
        case hearing
        /// Every sentence is in: Kit is making the voice, or finds that one more is needed.
        case checking
        case learned
        /// One plain line; nothing was learned and nothing changed.
        case failed(String)
    }

    /// Sentences to read, 4 to 6 seconds each: the first five, then the spare ones. Plain statements about nothing in
    /// particular, so that none is a command for OnlySky, and none is anything about the owner. In the language the owner speaks to
    /// OnlySky, which need not be the interface's.
    public nonisolated static func sentences(in language: AppLanguage) -> [String] {
        switch language {
        case .italian: italianSentences
        case .english: englishSentences
        }
    }

    private nonisolated static let italianSentences = [
        "Ieri pomeriggio ho camminato lungo il fiume, e l'acqua era limpida e tranquilla.",
        "Mia nonna preparava gli gnocchi ogni giovedì, con pomodoro fresco e basilico.",
        "In montagna l'aria è pungente, e al mattino presto i boschi sono coperti di neve.",
        "Il treno per Venezia è partito in orario, mentre la pioggia batteva sui vetri.",
        "Da bambini correvamo in cortile fino a sera, con le biciclette rosse e un pallone sgonfio.",
        "Lo zio Franco coltiva zucchine e melanzane dietro casa, vicino al vecchio pozzo.",
        "La libreria all'angolo profuma di carta e di legno, e il gatto dorme sullo scaffale.",
        "Al mercato c'erano ciliegie, fragole e albicocche, e una lunga fila di persone.",
    ]

    private nonisolated static let englishSentences = [
        "Yesterday afternoon the river was calm, and three small boats drifted past the bridge.",
        "Our neighbor bakes fresh bread every Thursday, with honey, walnuts, and a pinch of salt.",
        "Up in the mountains the air is sharp, and by early morning the woods are white with snow.",
        "The train to the coast was right on time, even though thick fog covered the whole valley.",
        "As children we chased each other around the yard until dark, and nobody was ever tired.",
        "Behind the old house there is a garden with yellow squash, green beans, and a deep well.",
        "The bookshop on the corner smells of paper and wood, and a gray cat naps by the window.",
        "The market was full of cherries, peaches, and strawberries, and the line was very long.",
    ]

    @Published public private(set) var phase: Phase = .starting
    /// The one to read now.
    @Published public private(set) var sentence: String
    /// Why the last one was refused, or why the count went down.
    public var note: String? { earlierDropped ? OwnerVoiceTexts.earlierDropped : refusal }
    @Published private var earlierDropped = false
    @Published private var refusal: String?
    @Published private var accepted = 0
    @Published private var asked = 5

    /// «Frase 2 di 5».
    public var progress: String { OwnerVoiceTexts.progress(min(accepted + 1, asked), of: asked) }

    /// A new voice was learned and saved.
    public var onLearned: (() -> Void)?

    private let language: @MainActor () -> AppLanguage
    private var sentences: [String]
    private let session: @MainActor () -> OwnerVoiceDriving?
    /// The session this learning belongs to, while the window is open.
    private var driver: OwnerVoiceDriving?
    private var isOpen = false
    private var index = 0
    private var token = 0
    private var hearing: Task<Void, Never>?
    /// The last one closed, still ending in Kit: the next begins after it.
    private var ending: Task<Void, Never>?

    /// `language`: the one the owner speaks, read as the window opens (it stays the same until the voice is learned).
    public init(language: @escaping @MainActor () -> AppLanguage = { .current }, session: @escaping @MainActor () -> OwnerVoiceDriving?) {
        self.language = language
        self.session = session
        sentences = Self.sentences(in: language())
        sentence = sentences[0]
    }

    /// The window opens. Does nothing while it is open.
    public func begin() {
        guard !isOpen else { return }
        isOpen = true
        reset()
        guard let driver = session() else {
            phase = .failed(OwnerVoiceTexts.noSession)
            return
        }
        self.driver = driver
        token += 1
        let token = token
        let ending = ending
        hearing = Task { @MainActor [weak self] in
            await ending?.value
            guard self?.token == token else { return }
            for await event in driver.beginVoiceEnrolment() {
                guard let self, self.token == token else { return }
                apply(event)
            }
            guard let self, self.token == token else { return }
            switch phase {
            case .learned, .failed: break
            case .starting, .hearing, .checking: phase = .failed(OwnerVoiceTexts.learningStopped)
            }
        }
    }

    /// The window closed, in whatever way and whatever it was showing.
    public func end() {
        guard isOpen else { return }
        isOpen = false
        token += 1
        hearing?.cancel()
        hearing = nil
        if let driver {
            let previous = ending
            ending = Task { @MainActor in
                await previous?.value
                await driver.endVoiceEnrolment()
            }
        }
        driver = nil
        reset()
    }

    /// «Riprova» after a failure: from the first sentence.
    public func retry() {
        end()
        begin()
    }

    private func reset() {
        phase = .starting
        accepted = 0
        asked = 5
        note(nil)
        index = 0
        sentences = Self.sentences(in: language())
        sentence = sentences[0]
    }

    private func apply(_ event: VoiceEnrolmentEvent) {
        switch event {
        case .ready:
            phase = .hearing
        case .accepted(let count, let needed):
            note(nil, earlierDropped: count < accepted)
            // The same count again with one more asked: the sentence for it is up already.
            if count != accepted { nextSentence() }
            accepted = count
            asked = max(1, needed)
            phase = count >= needed ? .checking : .hearing
        case .refused(let reason):
            note(DisplayText.clean(reason, maxLength: 200))
            nextSentence()
            phase = .hearing
        case .learned:
            note(nil)
            phase = .learned
            onLearned?()
        case .failed(let reason):
            note(nil)
            phase = .failed(DisplayText.clean(reason, maxLength: 300))
        }
    }

    private func note(_ refusal: String?, earlierDropped: Bool = false) {
        self.refusal = refusal
        self.earlierDropped = earlierDropped
    }

    /// The spare ones after the first five, then round again: never the one just read.
    private func nextSentence() {
        index = (index + 1) % sentences.count
        sentence = sentences[index]
    }
}
