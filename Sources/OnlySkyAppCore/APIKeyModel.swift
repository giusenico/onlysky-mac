// OnlySkyAppCore — the API key field of the settings. The key goes straight from the secure field to the
// Keychain (service and account as Platform and Kit define them) and the field is emptied at once, whatever
// the outcome. The UI only ever shows "presente" / "assente", from `contains` (attributes only): the stored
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
    /// The outcome of the last save/remove, in Italian.
    @Published public private(set) var message: String?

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

    public var statusText: String { status == .present ? "presente" : "assente" }

    public func refresh() {
        status = store.contains(keyName) ? .present : .absent
    }

    public func save() {
        let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = ""
        guard !value.isEmpty else {
            message = "Incolla la chiave nel campo, poi premi «Salva»."
            return
        }
        do {
            try store.write(keyName, value: value)
            forgetCachedKey()
            message = "Chiave salvata nel Portachiavi."
        } catch {
            message = "Salvataggio non riuscito: \(Self.describe(error, hiding: value))"
        }
        refresh()
        onChange?()
    }

    public func remove() {
        draft = ""
        do {
            try store.delete(keyName)
            forgetCachedKey()
            message = "Chiave rimossa dal Portachiavi."
        } catch {
            message = "Rimozione non riuscita: \(Self.describe(error, hiding: nil))"
        }
        refresh()
        onChange?()
    }

    /// The error's text without the key and without anything shaped like an Anthropic key.
    static func describe(_ error: Error, hiding secret: String?) -> String {
        var text = (error as? LocalizedError)?.errorDescription ?? (error as NSError).localizedDescription
        if let secret, !secret.isEmpty { text = text.replacingOccurrences(of: secret, with: "[redatto]") }
        text = text.replacingOccurrences(of: #"sk-ant-[A-Za-z0-9_\-]+"#, with: "[redatto]", options: .regularExpression)
        return ItalianText.clean(text, maxLength: 200)
    }
}
