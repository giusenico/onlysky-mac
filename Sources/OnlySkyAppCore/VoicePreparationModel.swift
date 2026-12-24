// OnlySkyAppCore — preparing the speech model. The first `prepare()` downloads ~480 MB, so it never starts by
// itself: only the onboarding button does it. After one success a flag is stored and later launches prepare
// automatically — but only if the model is still on disk (a load from cache, never a silent re-download).
import Combine
import Foundation

/// The transcriber's preparation (Speech's `ParakeetTranscriber` conforms in the app).
public protocol VoicePreparing: AnyObject, Sendable {
    var isPrepared: Bool { get }
    func prepare() async throws
}

@MainActor
public final class VoicePreparationModel: ObservableObject {
    public enum Phase: Equatable, Sendable {
        case notPrepared
        case preparing
        case ready
        /// Readable Italian reason; the button offers a retry.
        case failed(String)
    }

    public static let downloadButtonTitle = "Prepara la voce (scarica ~480 MB)"

    @Published public private(set) var phase: Phase = .notPrepared

    private let engine: VoicePreparing
    private let store: PreferenceStoring
    private let isModelCached: () -> Bool

    public init(engine: VoicePreparing, store: PreferenceStoring, isModelCached: @escaping () -> Bool) {
        self.engine = engine
        self.store = store
        self.isModelCached = isModelCached
        if engine.isPrepared { phase = .ready }
    }

    public var isReady: Bool { phase == .ready }

    var hasPreparedBefore: Bool { store.object(forKey: PreferenceKey.voicePrepared) as? Bool ?? false }

    /// At launch: prepare only if a previous launch succeeded and the model is still cached.
    public func launch() {
        guard phase == .notPrepared else { return }
        guard hasPreparedBefore else { return }
        guard isModelCached() else {
            // The model was deleted: preparing now would download it again without asking.
            store.removeObject(forKey: PreferenceKey.voicePrepared)
            return
        }
        run()
    }

    /// The onboarding button: the only way the first download starts.
    public func prepareExplicitly() {
        run()
    }

    private func run() {
        switch phase {
        case .preparing, .ready: return
        case .notPrepared, .failed: break
        }
        phase = .preparing
        let engine = engine
        Task { @MainActor [weak self] in
            do {
                try await engine.prepare()
                self?.succeeded()
            } catch {
                self?.phase = .failed(Self.message(for: error))
            }
        }
    }

    private func succeeded() {
        store.set(true, forKey: PreferenceKey.voicePrepared)
        phase = .ready
    }

    static func message(for error: Error) -> String {
        let detail = (error as? LocalizedError)?.errorDescription ?? (error as NSError).localizedDescription
        return "Preparazione della voce non riuscita (\(ItalianText.clean(detail, maxLength: 160))). Puoi riprovare; "
            + "intanto i comandi scritti funzionano."
    }
}
