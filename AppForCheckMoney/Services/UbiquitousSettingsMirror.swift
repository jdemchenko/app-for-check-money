import Foundation

/// Mirrors ledger-relevant UserDefaults into iCloud KVS so budgets / currency
/// prefs follow the same Apple ID across devices (SwiftData does not cover these).
/// Device-local: App Lock, reminders, appearance, onboarding.
///
/// Race rule: never dump local defaults over an existing remote value.
/// Pull first; push only user edits or keys that are still missing remotely.
enum UbiquitousSettingsMirror {
    private static let prefix = "cm.sync."
    private static let tsPrefix = "cm.sync.ts."
    private static let localTsPrefix = "cm.sync.localTs."

    private static var store: NSUbiquitousKeyValueStore { .default }
    private static var didStart = false
    /// After first KVS initial/server sync, missing remote keys may be seeded from local.
    private static var receivedInitialSync = false

    /// Keys we push/pull (UserDefaults key → KVS suffix).
    static let mirroredUserDefaultsKeys: [String] = [
        "settings.budget.enabled",
        "settings.budget.amount",
        "settings.budget.currency",
        "settings.budget.categories",
        "settings.budget.accounts",
        "settings.limit.accounts",
        "settings.limit.notices.enabled",
        "settings.icloud.prefer",
        "app.currency.display",
        "app.currency.entry",
        "app.currency.bareRuble",
        "app.currency.bareRuble.promptDone",
        EnabledCurrencies.userDefaultsKey,
        "initialBalance.prompt.shown",
    ]

    static func start() {
        guard !didStart else { return }
        didStart = true

        NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: store,
            queue: .main
        ) { note in
            applyRemote(note)
        }
        _ = store.synchronize()
        // Pull only — never pushAll on launch (fresh device defaults must not clobber peer).
        pullAllIntoUserDefaults()
        notifySettingsObservers()
    }

    /// Call after local UserDefaults writes for mirrored keys (user edits).
    static func pushUserDefaultsKey(_ key: String) {
        guard mirroredUserDefaultsKeys.contains(key) else { return }
        let defaults = UserDefaults.standard
        let kvsKey = prefix + key
        let remoteTsKey = tsPrefix + key
        let localTsKey = localTsPrefix + key

        guard let value = defaults.object(forKey: key) else { return }

        let remoteExists = store.object(forKey: kvsKey) != nil
        let remoteTs = store.object(forKey: remoteTsKey) as? Double ?? 0
        let localTs = defaults.object(forKey: localTsKey) as? Double ?? 0

        // Before initial sync, never overwrite a remote value that already exists.
        if remoteExists, !receivedInitialSync {
            return
        }
        // Timestamp merge: do not push stale local over newer remote.
        if remoteExists, remoteTs > localTs {
            return
        }

        let now = Date().timeIntervalSince1970
        store.set(value, forKey: kvsKey)
        store.set(now, forKey: remoteTsKey)
        defaults.set(now, forKey: localTsKey)
        store.synchronize()
    }

    /// Apply every remote key that wins the timestamp merge into UserDefaults.
    static func pullAllIntoUserDefaults() {
        let defaults = UserDefaults.standard
        var changed = false
        for key in mirroredUserDefaultsKeys {
            if applyRemoteValueIfNewer(for: key, defaults: defaults) {
                changed = true
            }
        }
        if changed {
            notifySettingsObservers()
        }
    }

    /// After initial sync, upload local-only keys that the peer never wrote.
    private static func pushLocalWhereRemoteMissing() {
        let defaults = UserDefaults.standard
        for key in mirroredUserDefaultsKeys {
            let kvsKey = prefix + key
            guard store.object(forKey: kvsKey) == nil else { continue }
            guard defaults.object(forKey: key) != nil else { continue }
            let now = Date().timeIntervalSince1970
            if let value = defaults.object(forKey: key) {
                store.set(value, forKey: kvsKey)
                store.set(now, forKey: tsPrefix + key)
                defaults.set(now, forKey: localTsPrefix + key)
            }
        }
        store.synchronize()
    }

    private static func applyRemoteValueIfNewer(for key: String, defaults: UserDefaults) -> Bool {
        let kvsKey = prefix + key
        let remoteTsKey = tsPrefix + key
        let localTsKey = localTsPrefix + key
        guard let value = store.object(forKey: kvsKey) else { return false }

        let remoteTs = store.object(forKey: remoteTsKey) as? Double ?? 1
        let localTs = defaults.object(forKey: localTsKey) as? Double ?? 0
        // Remote wins when newer or equal, or when local never recorded a user edit.
        guard remoteTs >= localTs else { return false }

        let existing = defaults.object(forKey: key)
        if let existing, isEqualUserDefaultsValue(existing, value) {
            if localTs < remoteTs {
                defaults.set(remoteTs, forKey: localTsKey)
            }
            return false
        }
        defaults.set(value, forKey: key)
        defaults.set(remoteTs, forKey: localTsKey)
        return true
    }

    private static func applyRemote(_ note: Notification) {
        guard
            let info = note.userInfo,
            let changeReason = info[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
        else { return }

        let remoteChanges: Set<Int> = [
            NSUbiquitousKeyValueStoreServerChange,
            NSUbiquitousKeyValueStoreInitialSyncChange,
            NSUbiquitousKeyValueStoreQuotaViolationChange,
        ]
        guard remoteChanges.contains(changeReason) else { return }

        if changeReason == NSUbiquitousKeyValueStoreInitialSyncChange {
            receivedInitialSync = true
        }

        let changedKeys = (info[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String]) ?? []
        let defaults = UserDefaults.standard
        var changed = false
        if changedKeys.isEmpty {
            // Initial sync sometimes omits the key list — pull everything.
            for key in mirroredUserDefaultsKeys {
                if applyRemoteValueIfNewer(for: key, defaults: defaults) {
                    changed = true
                }
            }
        } else {
            for kvsKey in changedKeys {
                guard kvsKey.hasPrefix(prefix), !kvsKey.hasPrefix(tsPrefix) else { continue }
                let udKey = String(kvsKey.dropFirst(prefix.count))
                guard mirroredUserDefaultsKeys.contains(udKey) else { continue }
                if applyRemoteValueIfNewer(for: udKey, defaults: defaults) {
                    changed = true
                }
            }
        }

        if changeReason == NSUbiquitousKeyValueStoreInitialSyncChange {
            pushLocalWhereRemoteMissing()
        }

        if changed || changeReason == NSUbiquitousKeyValueStoreInitialSyncChange {
            notifySettingsObservers()
        }
    }

    private static func notifySettingsObservers() {
        NotificationCenter.default.post(
            name: .checkMoneyUbiquitousSettingsDidChange,
            object: nil
        )
    }

    private static func isEqualUserDefaultsValue(_ a: Any, _ b: Any) -> Bool {
        switch (a, b) {
        case let (lhs as Data, rhs as Data):
            return lhs == rhs
        case let (lhs as String, rhs as String):
            return lhs == rhs
        case let (lhs as NSNumber, rhs as NSNumber):
            return lhs.isEqual(to: rhs)
        default:
            return false
        }
    }
}

extension Notification.Name {
    static let checkMoneyUbiquitousSettingsDidChange = Notification.Name(
        "checkMoney.ubiquitousSettings.didChange"
    )
}
