import Foundation

/// Mirrors ledger-relevant UserDefaults into iCloud KVS so budgets / currency
/// prefs follow the same Apple ID across devices (SwiftData does not cover these).
/// Device-local: App Lock, reminders, appearance, onboarding.
enum UbiquitousSettingsMirror {
    private static let prefix = "cm.sync."

    private static var store: NSUbiquitousKeyValueStore { .default }

    /// Keys we push/pull (UserDefaults key → KVS suffix).
    private static let mirroredUserDefaultsKeys: [String] = [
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
        "initialBalance.prompt.shown",
    ]

    static func start() {
        NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: store,
            queue: .main
        ) { note in
            applyRemote(note)
        }
        store.synchronize()
        // Pull remote first so a fresh install adopts the other device's prefs.
        pullAllIntoUserDefaults()
        pushAllFromUserDefaults()
    }

    /// Call after local UserDefaults writes for mirrored keys.
    static func pushUserDefaultsKey(_ key: String) {
        guard mirroredUserDefaultsKeys.contains(key) else { return }
        let defaults = UserDefaults.standard
        let kvsKey = prefix + key
        if let data = defaults.data(forKey: key) {
            store.set(data, forKey: kvsKey)
        } else if let value = defaults.object(forKey: key) {
            store.set(value, forKey: kvsKey)
        }
        store.synchronize()
    }

    static func pushAllFromUserDefaults() {
        for key in mirroredUserDefaultsKeys {
            pushUserDefaultsKey(key)
        }
    }

    static func pullAllIntoUserDefaults() {
        let defaults = UserDefaults.standard
        for key in mirroredUserDefaultsKeys {
            let kvsKey = prefix + key
            guard let value = store.object(forKey: kvsKey) else { continue }
            // Do not clobber a richer local budget with empty remote on first launch
            // of a device that has never synced — only apply when remote has a value.
            defaults.set(value, forKey: key)
        }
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

        let changedKeys = (info[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String]) ?? []
        let defaults = UserDefaults.standard
        for kvsKey in changedKeys {
            guard kvsKey.hasPrefix(prefix) else { continue }
            let udKey = String(kvsKey.dropFirst(prefix.count))
            guard mirroredUserDefaultsKeys.contains(udKey) else { continue }
            if let value = store.object(forKey: kvsKey) {
                defaults.set(value, forKey: udKey)
            }
        }

        NotificationCenter.default.post(name: .checkMoneyUbiquitousSettingsDidChange, object: nil)
    }
}

extension Notification.Name {
    static let checkMoneyUbiquitousSettingsDidChange = Notification.Name(
        "checkMoney.ubiquitousSettings.didChange"
    )
}
