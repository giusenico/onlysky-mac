// OnlySkyKit — the API key, read from the secret store lazily: at the first request that needs it, and at
// most once per process. Building a composition reads no secret (the app at launch, a rebuild after a
// settings change, the CLI's dry run, `doctor`): each read of an item that another build of the app or
// CLI created can show a macOS access dialog, so a turn that never calls a model never reads it.
//
// The key stays in this process's memory only. Presence is checked on every lookup (that check asks for
// attributes only, reads no secret and shows no dialog): a removed key is forgotten at once, a newly saved
// one is read at the next request. A replaced key, or a read the user refused (the dialog cancelled),
// stays remembered until `LiveComposition.forgetCachedKey()` or a rejection (401); a transient failure
// (Keychain locked) is not remembered.
import Foundation
import OnlySkyContract
import OnlySkyPlatform
import Security

extension LiveComposition {
    /// Forgets the key (and any failed read) remembered in memory: the next composition reads the store
    /// again. Call it after the key is saved or removed.
    public static func forgetCachedKey() {
        APIKeyMemory.shared.forgetAll()
    }
}

/// One composition's API key: never read while the composition is built, read at the first request that
/// needs it through the process-wide `APIKeyMemory` (so at most once per process), and forgotten on a
/// rejection. It remembers why the last lookup found no key, for the model routes' message.
final class LazyAPIKey: Sendable {
    let name: String
    let store: any SecretStoring
    private let memory: APIKeyMemory
    private let lastLookup = LockedState<StoredKey?>(nil)

    init(name: String = LiveComposition.apiKeyName, store: any SecretStoring, memory: APIKeyMemory = .shared) {
        self.name = name
        self.store = store
        self.memory = memory
    }

    /// Presence only, for building: never reads the secret, so never shows a dialog. A store that cannot
    /// tell counts as holding a key; the first request finds out.
    var presence: APIKeyStatus {
        guard let checking = store as? SecretPresenceChecking else { return .present }
        return checking.contains(name) ? .present : .absent
    }

    /// For the Claude clients' key provider, asked on every request: the key (read once, then from
    /// memory), or nil when it is absent, blank or unreadable.
    func current() -> String? {
        let outcome = memory.lookup(name, in: store)
        lastLookup.withLock { $0 = outcome }
        if case .key(let key) = outcome { return key }
        return nil
    }

    /// The API rejected the key: the next request reads the store again.
    func forget() {
        memory.forget(name, in: store)
    }

    /// What a model route says when a request found no key: it exists but could not be read, or it is
    /// missing (absent or blank).
    var unavailableMessage: String {
        if case .unreadable? = lastLookup.withLock({ $0 }) { return Messages.keyUnreadable }
        return Messages.missingKey
    }
}

/// What reading the key gave.
enum StoredKey: Equatable, Sendable {
    case key(String)
    case absent
    /// The store failed; carries a message without the secret.
    case unreadable(String)
}

final class APIKeyMemory: @unchecked Sendable {
    static let shared = APIKeyMemory()

    private struct Entry {
        /// The store object this entry belongs to (class stores), to tell it from a later object that
        /// reuses its address. Nil for the Keychain, which is identified by its service.
        weak var owner: AnyObject?
        let isObject: Bool
        let value: StoredKey
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]

    /// The key `name` in `store`: presence first (an absent key is never read, and any remembered value
    /// is dropped), then the remembered outcome, else one read. A key or a failed read is remembered; a
    /// read that found nothing is not (reading a missing item shows no dialog, and a key saved later must
    /// be seen). Stores that are neither the Keychain nor objects are read every time.
    func lookup(_ name: String, in store: any SecretStoring) -> StoredKey {
        let identity = Self.identity(of: store, name: name)
        lock.lock()
        defer { lock.unlock() }
        if let presence = store as? SecretPresenceChecking, !presence.contains(name) {
            if let identity { entries[identity.id] = nil }
            return .absent
        }
        if let identity, let entry = entries[identity.id], !entry.isObject || entry.owner === identity.owner {
            return entry.value
        }
        let (value, remember) = Self.read(name, from: store)
        if let identity, remember {
            entries[identity.id] = Entry(owner: identity.owner, isObject: identity.owner != nil, value: value)
        }
        return value
    }

    /// Forgets what is remembered for the key `name` of `store` only (the API rejected it).
    func forget(_ name: String, in store: any SecretStoring) {
        guard let identity = Self.identity(of: store, name: name) else { return }
        lock.lock()
        entries[identity.id] = nil
        lock.unlock()
    }

    func forgetAll() {
        lock.lock()
        entries.removeAll()
        lock.unlock()
    }

    /// The read's outcome and whether to remember it: a key, or a read the user refused (the access dialog
    /// cancelled, authentication failed), which would show the same dialog again on every rebuild. A
    /// transient failure (Keychain locked, no user interaction allowed, any other error) is read again next
    /// time, and so is a read that found nothing.
    private static func read(_ name: String, from store: any SecretStoring) -> (StoredKey, remember: Bool) {
        do {
            let stored = try store.read(name)?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let stored, !stored.isEmpty else { return (.absent, false) }
            return (.key(stored), true)
        } catch {
            return (.unreadable(Messages.describe(error)), isRefusal(error))
        }
    }

    static func isRefusal(_ error: Error) -> Bool {
        guard let keychain = error as? KeychainError else { return false }
        return keychain.status == errSecUserCanceled || keychain.status == errSecAuthFailed
    }

    private static func identity(of store: any SecretStoring, name: String) -> (id: String, owner: AnyObject?)? {
        if let keychain = store as? KeychainStore {
            return ("keychain:\(keychain.service):\(name)", nil)
        }
        guard type(of: store) is AnyClass else { return nil }
        let object = store as AnyObject
        return ("object:\(ObjectIdentifier(object).hashValue):\(name)", object)
    }
}
