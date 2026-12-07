import Foundation
import Combine

/// Auth surface for future Sign in with Apple / account restore.
/// UI-only for now — no network, no CloudKit, no wipe.
enum AccountState: String, Codable, CaseIterable, Identifiable {
    case guest
    case signedIn

    var id: String { rawValue }
}

/// How often guest/signed-in data should sync once CloudKit lands.
enum SyncFrequency: String, Codable, CaseIterable, Identifiable, Hashable {
    case daily
    case weekly
    case monthly
    case off

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .daily: return "account.sync.frequency.daily"
        case .weekly: return "account.sync.frequency.weekly"
        case .monthly: return "account.sync.frequency.monthly"
        case .off: return "account.sync.frequency.off"
        }
    }
}

/// Preferences for guest banner + future account / iCloud sync.
/// Keys are stable so a later backend can read the same UserDefaults.
@MainActor
final class AccountStore: ObservableObject {
    static let shared = AccountStore()

    enum Key {
        static let state = "account.state"
        static let iCloudSyncEnabled = "account.sync.icloud.enabled"
        static let syncFrequency = "account.sync.frequency"
    }

    private let defaults: UserDefaults

    @Published var state: AccountState {
        didSet { defaults.set(state.rawValue, forKey: Key.state) }
    }

    /// Master switch for future iCloud sync (no CloudKit wiring yet).
    @Published var iCloudSyncEnabled: Bool {
        didSet { defaults.set(iCloudSyncEnabled, forKey: Key.iCloudSyncEnabled) }
    }

    @Published var syncFrequency: SyncFrequency {
        didSet { defaults.set(syncFrequency.rawValue, forKey: Key.syncFrequency) }
    }

    /// Guest banner stays visible until a real account exists.
    var showsGuestBanner: Bool { state == .guest }

    /// Notice when sync is off — UI only; never deletes data.
    var showsSyncWipeWarning: Bool {
        !iCloudSyncEnabled || syncFrequency == .off
    }

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let raw = defaults.string(forKey: Key.state),
           let parsed = AccountState(rawValue: raw) {
            state = parsed
        } else {
            state = .guest
        }
        if defaults.object(forKey: Key.iCloudSyncEnabled) != nil {
            iCloudSyncEnabled = defaults.bool(forKey: Key.iCloudSyncEnabled)
        } else {
            iCloudSyncEnabled = false
        }
        if let raw = defaults.string(forKey: Key.syncFrequency),
           let parsed = SyncFrequency(rawValue: raw) {
            syncFrequency = parsed
        } else {
            syncFrequency = .off
        }
    }
}
