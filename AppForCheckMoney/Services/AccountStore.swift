import Foundation
import Combine
import AuthenticationServices

/// Auth surface for Sign in with Apple (local-only; no backend / CloudKit).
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

/// Guest banner + Apple account prefs. Ledger data is never wiped by sign-in/out.
@MainActor
final class AccountStore: ObservableObject {
    static let shared = AccountStore()

    enum Key {
        static let state = "account.state"
        static let appleFullName = "account.apple.fullName"
        static let appleEmail = "account.apple.email"
        static let iCloudSyncEnabled = "account.sync.icloud.enabled"
        static let syncFrequency = "account.sync.frequency"
        /// One-shot full-screen Sign in / Guest gate after onboarding.
        static let firstAccountGateDone = "account.gate.done"
    }

    private let defaults: UserDefaults

    @Published var state: AccountState {
        didSet { defaults.set(state.rawValue, forKey: Key.state) }
    }

    /// Persisted: user already chose Sign in or Continue as guest on the first-launch gate.
    @Published private(set) var firstAccountGateDone: Bool {
        didSet { defaults.set(firstAccountGateDone, forKey: Key.firstAccountGateDone) }
    }

    /// Apple full name from the first successful authorization (rarely re-sent).
    @Published var appleFullName: String {
        didSet { defaults.set(appleFullName, forKey: Key.appleFullName) }
    }

    /// Apple email from the first successful authorization (rarely re-sent).
    @Published var appleEmail: String {
        didSet { defaults.set(appleEmail, forKey: Key.appleEmail) }
    }

    /// Quiet inline error after a failed Sign in with Apple attempt (not cancel).
    @Published var signInErrorMessage: String?

    /// Brief progress while applying a successful Apple credential (gate dismisses immediately).
    @Published private(set) var isApplyingSignIn: Bool = false

    /// Legacy preference key (ledger sync is always attempted via CloudKit private DB).
    @Published var iCloudSyncEnabled: Bool {
        didSet { defaults.set(iCloudSyncEnabled, forKey: Key.iCloudSyncEnabled) }
    }

    @Published var syncFrequency: SyncFrequency {
        didSet { defaults.set(syncFrequency.rawValue, forKey: Key.syncFrequency) }
    }

    /// Guest banner stays visible until a real Apple account is linked on-device.
    var showsGuestBanner: Bool { state == .guest }

    /// Full-screen gate after onboarding — once per install unless already signed in.
    var needsFirstAccountGate: Bool {
        !firstAccountGateDone && state != .signedIn
    }

    /// Notice when sync prefs are off — UI only; sign-out never deletes data.
    var showsSyncWipeWarning: Bool {
        state == .signedIn && (!iCloudSyncEnabled || syncFrequency == .off)
    }

    /// Real SIWA full name only (never «Аккаунт» / «Apple ID» / email local-part).
    var appleFullNameDisplay: String? {
        let name = appleFullName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let lowered = name.lowercased()
        if lowered == "apple id" || lowered == "appleid" { return nil }
        if name == L10n.string("account.signedIn.anonymousName") { return nil }
        if name == L10n.string("account.appleIDFallback") { return nil }
        return name
    }

    /// Visible account label when a real name exists; otherwise empty (UI hides the row).
    /// Never «Guest», never the literal «Apple ID» / «Аккаунт».
    var resolvedAppleDisplayName: String {
        appleFullNameDisplay ?? ""
    }

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        // Resolve locals first — never read `self.state` / other properties mid-init.
        let hasKeychainUser = AppleSignInKeychain.loadUserIdentifier() != nil
        let resolvedState: AccountState = hasKeychainUser ? .signedIn : .guest
        if let raw = defaults.string(forKey: Key.state),
           let parsed = AccountState(rawValue: raw) {
            if parsed != resolvedState {
                defaults.set(resolvedState.rawValue, forKey: Key.state)
            }
        } else {
            defaults.set(resolvedState.rawValue, forKey: Key.state)
        }

        // One-time: drop legacy local «Гость» / custom profile.displayName leftovers.
        defaults.removeObject(forKey: "profile.displayName")
        _ = ProfileStore.shared

        let fullName = defaults.string(forKey: Key.appleFullName) ?? ""
        let email = defaults.string(forKey: Key.appleEmail) ?? ""
        let iCloudEnabled: Bool
        if defaults.object(forKey: Key.iCloudSyncEnabled) != nil {
            iCloudEnabled = defaults.bool(forKey: Key.iCloudSyncEnabled)
        } else {
            iCloudEnabled = false
        }
        let frequency: SyncFrequency
        if let raw = defaults.string(forKey: Key.syncFrequency),
           let parsed = SyncFrequency(rawValue: raw) {
            frequency = parsed
        } else {
            frequency = .off
        }

        // Skip gate when already signed in, or when upgrading an install that already finished onboarding.
        // Fresh installs keep onboarding.done=false here, so the gate still appears after onboarding.
        let alreadyOnboarded = defaults.bool(forKey: "settings.onboarding.done")
        let gateDone = defaults.bool(forKey: Key.firstAccountGateDone)
            || hasKeychainUser
            || alreadyOnboarded

        state = resolvedState
        appleFullName = fullName
        appleEmail = email
        signInErrorMessage = nil
        iCloudSyncEnabled = iCloudEnabled
        syncFrequency = frequency
        firstAccountGateDone = gateDone
        if gateDone, !defaults.bool(forKey: Key.firstAccountGateDone) {
            defaults.set(true, forKey: Key.firstAccountGateDone)
        }
    }

    // MARK: - Sign in with Apple

    func handleAuthorizationResult(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                signInErrorMessage = L10n.string("account.signIn.error")
                return
            }
            applyAppleCredential(credential)
        case .failure(let error):
            if let authError = error as? ASAuthorizationError, authError.code == .canceled {
                return
            }
            signInErrorMessage = L10n.string("account.signIn.error")
        }
    }

    func applyAppleCredential(_ credential: ASAuthorizationAppleIDCredential) {
        let userID = credential.user
        guard !userID.isEmpty else {
            isApplyingSignIn = false
            signInErrorMessage = L10n.string("account.signIn.error")
            return
        }

        isApplyingSignIn = true
        // Flip UI first — do not await Keychain / network / sync before dismiss.
        state = .signedIn
        signInErrorMessage = nil
        completeFirstAccountGate()

        // Apple only sends fullName / email on the first authorization for this Apple ID.
        if let fullName = credential.fullName {
            let formatted = PersonNameComponentsFormatter.localizedString(
                from: fullName,
                style: .default
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            if !formatted.isEmpty {
                appleFullName = formatted
            }
        }
        if let email = credential.email?.trimmingCharacters(in: .whitespacesAndNewlines),
           !email.isEmpty {
            appleEmail = email
        }

        // Persist identity off the critical path (Keychain write can hitch on some devices).
        Task.detached(priority: .utility) {
            AppleSignInKeychain.saveUserIdentifier(userID)
        }

        // Clear progress after the next frame so the gate/sheet can dismiss first.
        Task { @MainActor in
            isApplyingSignIn = false
        }
    }

    /// Local sign-out only — never deletes ledger data.
    /// Keeps name/email so a later re-auth without Apple's name payload still shows the person.
    /// Does not re-open the first-launch gate.
    func signOut() {
        AppleSignInKeychain.clearUserIdentifier()
        state = .guest
        signInErrorMessage = nil
    }

    /// App Store account-deletion path for Sign in with Apple (Guideline 5.1.1(v)).
    /// Clears the local Apple link (Keychain + cached name/email). Ledger stays unless the
    /// user also deletes the app or replaces data via import.
    func deleteAppleAccountLink() {
        AppleSignInKeychain.clearUserIdentifier()
        appleFullName = ""
        appleEmail = ""
        state = .guest
        signInErrorMessage = nil
    }

    func completeFirstAccountGate() {
        guard !firstAccountGateDone else { return }
        firstAccountGateDone = true
    }

    func continueAsGuestFromGate() {
        state = .guest
        signInErrorMessage = nil
        completeFirstAccountGate()
    }

    /// Call on launch / become-active. Does not block UI or LaunchWow.
    func refreshCredentialStateIfNeeded() {
        guard let userID = AppleSignInKeychain.loadUserIdentifier() else {
            if state == .signedIn {
                // Lost Keychain entry → treat as guest; keep local ledger + cached name/email.
                state = .guest
            }
            return
        }
        let provider = ASAuthorizationAppleIDProvider()
        provider.getCredentialState(forUserID: userID) { [weak self] credentialState, _ in
            Task { @MainActor in
                guard let self else { return }
                switch credentialState {
                case .revoked, .notFound:
                    self.signOut()
                case .authorized:
                    if self.state != .signedIn {
                        self.state = .signedIn
                    }
                case .transferred:
                    if self.state != .signedIn {
                        self.state = .signedIn
                    }
                @unknown default:
                    break
                }
            }
        }
    }
}
