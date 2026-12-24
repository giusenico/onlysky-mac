// OnlySkyAppCore — the API key field of the settings. The key goes straight from the secure field to the
// Keychain (service and account as Platform and Kit define them) and the field is emptied at once, whatever
// the outcome. The UI only ever shows «presente» / «assente», from `contains` (attributes only): the stored
// value is never read here. Messages never carry the value.
import Combine
import Foundation
import OnlySkyContract
import OnlySkyKit

@MainActor
public final class APIKeyModel: ObservableObject {
    public typealias Store = SecretStoring & SecretPresenceChecking

    public enum Status: Equatable, Sendable {
        case present, absent
    }

    /// Kit's Keychain account for the Anthropic key (service `local.onlysky`).
    public nonisolated static let defaultKeyName = LiveComposition.apiKeyName

    /// Bound to the `SecureField`; emptied by `save()`.
    @Published public var draft = ""
    @Published public private(set) var status: Status = .absent
    @Published private var outcome: Outcome?

    /// What the last save or removal came to. Kept instead of its text, which follows the interface's language.
    private enum Outcome {
        case emptyField, saved, removed
        case notSaved(String), notRemoved(String)
    }

    /// The outcome of the last save or removal, in words.
    public var message: String? {
        switch outcome {
        case nil: nil
        case .emptyField: tr("Incolla la chiave nel campo, poi premi «Salva».", "Paste your key in the field, then click “Save”.")
        case .saved: tr("Chiave salvata nel Portachiavi.", "Key saved in your Keychain.")
        case .removed: tr("Chiave rimossa dal Portachiavi.", "Key removed from your Keychain.")
        case .notSaved(let reason): tr("Salvataggio non riuscito: \(reason)", "Couldn’t save the key: \(reason)")
        case .notRemoved(let reason): tr("Rimozione non riuscita: \(reason)", "Couldn’t remove the key: \(reason)")
        }
    }

    /// Called after the stored key changed (saved or removed): the session must be rebuilt.
    public var onChange: (() -> Void)?

    private let store: Store
    private let keyName: String
    private let forgetCachedKey: @MainActor () -> Void

    /// `forgetCachedKey`: Kit keeps the key read from the Keychain in memory; after a save or a removal the
    /// next session must read the store again (`LiveComposition.forgetCachedKey`). Called before `onChange`.
    public init(
        store: Store, keyName: String = APIKeyModel.defaultKeyName,
        forgetCachedKey: @escaping @MainActor () -> Void = { LiveComposition.forgetCachedKey() }
    ) {
        self.store = store
        self.keyName = keyName
        self.forgetCachedKey = forgetCachedKey
        refresh()
    }

    public var statusText: String { status == .present ? tr("presente", "saved") : tr("assente", "not set") }

    public func refresh() {
        status = store.contains(keyName) ? .present : .absent
    }

    public func save() {
        let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = ""
        guard !value.isEmpty else {
            outcome = .emptyField
            return
        }
        do {
            try store.write(keyName, value: value)
            forgetCachedKey()
            outcome = .saved
        } catch {
            outcome = .notSaved(Self.describe(error, hiding: value))
        }
        refresh()
        onChange?()
    }

    public func remove() {
        draft = ""
        do {
            try store.delete(keyName)
            forgetCachedKey()
            outcome = .removed
        } catch {
            outcome = .notRemoved(Self.describe(error, hiding: nil))
        }
        refresh()
        onChange?()
    }

    /// The error's text without the key and without anything shaped like an Anthropic key.
    static func describe(_ error: Error, hiding secret: String?) -> String {
        var text = (error as? LocalizedError)?.errorDescription ?? (error as NSError).localizedDescription
        let redacted = tr("[redatto]", "[redacted]")
        if let secret, !secret.isEmpty { text = text.replacingOccurrences(of: secret, with: redacted) }
        text = text.replacingOccurrences(of: #"sk-ant-[A-Za-z0-9_\-]+"#, with: redacted, options: .regularExpression)
        return DisplayText.clean(text, maxLength: 200)
    }
}
