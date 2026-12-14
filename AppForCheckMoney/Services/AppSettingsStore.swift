import Foundation
import Combine
import SwiftUI
import UIKit

/// Preference keys (outside `@MainActor` type so intents can read UserDefaults safely).
enum AppSettingsKey {
    static let budgetEnabled = "settings.budget.enabled"
    static let budgetAmount = "settings.budget.amount"
    static let budgetCurrency = "settings.budget.currency"
    static let categoryBudgets = "settings.budget.categories"
    static let accountBudgets = "settings.budget.accounts"
    static let accountLimits = "settings.limit.accounts"
    static let limitNoticesEnabled = "settings.limit.notices.enabled"
    static let lockEnabled = "settings.lock.enabled"
    static let onboardingDone = "settings.onboarding.done"
    static let iCloudPrefer = "settings.icloud.prefer"
    static let reminderEnabled = "settings.reminder.enabled"
    static let reminderHour = "settings.reminder.hour"
    static let language = "settings.language"
    static let appearance = "settings.appearance"
    /// Soft limit / milestone tone (device-local, default on).
    static let calmModeEnabled = "settings.calmMode.enabled"
    static let liveActivityEnabled = "settings.liveActivity.enabled"
}

/// Lightweight preferences (budget, lock, onboarding).
/// Budget / limit keys mirror to iCloud KVS; lock / reminder / appearance stay device-local.
@MainActor
final class AppSettingsStore: ObservableObject {
    static let shared = AppSettingsStore()

    private let defaults: UserDefaults
    typealias Key = AppSettingsKey

    /// Nonisolated UserDefaults read for App Intents / background helpers.
    nonisolated static func readPreferredLanguage(
        defaults: UserDefaults = .standard
    ) -> AppLanguage {
        AppLanguage.parse(defaults.string(forKey: AppSettingsKey.language))
    }

    /// Snapshot of mirrored prefs safe to read off the main actor (UserDefaults).
    nonisolated static func readMirroredBudgetEnabled(
        defaults: UserDefaults = .standard
    ) -> Bool {
        defaults.bool(forKey: AppSettingsKey.budgetEnabled)
    }

    @Published var budgetEnabled: Bool {
        didSet {
            defaults.set(budgetEnabled, forKey: Key.budgetEnabled)
            guard !suppressMirrorPush else { return }
            UbiquitousSettingsMirror.pushUserDefaultsKey(Key.budgetEnabled)
        }
    }

    /// Monthly spend limit in `budgetCurrency` (display-side comparison uses conversion).
    @Published var budgetAmount: Double {
        didSet {
            defaults.set(budgetAmount, forKey: Key.budgetAmount)
            guard !suppressMirrorPush else { return }
            UbiquitousSettingsMirror.pushUserDefaultsKey(Key.budgetAmount)
        }
    }

    @Published var budgetCurrency: AppCurrency {
        didSet {
            defaults.set(budgetCurrency.rawValue, forKey: Key.budgetCurrency)
            guard !suppressMirrorPush else { return }
            UbiquitousSettingsMirror.pushUserDefaultsKey(Key.budgetCurrency)
        }
    }

    /// Optional per-category monthly limits (same currency as `budgetCurrency`).
    @Published var categoryBudgets: [String: Double] {
        didSet { persistCategoryBudgets() }
    }

    /// Legacy flat caps (budget currency). Migrated into `accountLimits` when present.
    @Published var accountBudgets: [String: Double] {
        didSet { persistAccountBudgets() }
    }

    /// Per-account monthly spend limits in **account currency**, with alert prefs.
    @Published var accountLimits: [String: AccountLimitPrefs] {
        didSet { persistAccountLimits() }
    }

    /// Master switch for remaining-limit local notifications (Settings).
    @Published var limitNoticesEnabled: Bool {
        didSet {
            defaults.set(limitNoticesEnabled, forKey: Key.limitNoticesEnabled)
            guard !suppressMirrorPush else { return }
            UbiquitousSettingsMirror.pushUserDefaultsKey(Key.limitNoticesEnabled)
        }
    }

    @Published var lockEnabled: Bool {
        didSet { defaults.set(lockEnabled, forKey: Key.lockEnabled) }
    }

    @Published var onboardingDone: Bool {
        didSet { defaults.set(onboardingDone, forKey: Key.onboardingDone) }
    }

    /// Kept for upgrades; CloudKit private DB is always attempted at container open.
    @Published var preferiCloudSync: Bool {
        didSet {
            defaults.set(preferiCloudSync, forKey: Key.iCloudPrefer)
            guard !suppressMirrorPush else { return }
            UbiquitousSettingsMirror.pushUserDefaultsKey(Key.iCloudPrefer)
        }
    }

    @Published var reminderEnabled: Bool {
        didSet {
            defaults.set(reminderEnabled, forKey: Key.reminderEnabled)
            guard !suppressReminderSideEffects else { return }
            Task { @MainActor in
                let ok = await ReminderService.apply(enabled: reminderEnabled, hour: reminderHour)
                if reminderEnabled && !ok {
                    suppressReminderSideEffects = true
                    reminderEnabled = false
                    suppressReminderSideEffects = false
                    reminderDeniedBanner = true
                } else if ok {
                    reminderDeniedBanner = false
                }
            }
        }
    }

    /// Lock Screen + Dynamic Island budget pace. Device-local; default off.
    @Published var liveActivityEnabled: Bool {
        didSet {
            defaults.set(liveActivityEnabled, forKey: Key.liveActivityEnabled)
            if !liveActivityEnabled {
                LiveActivityController.endAll(dismissal: .immediate)
            }
        }
    }

    /// Local hour (0…23) for the optional daily log nudge.
    @Published var reminderHour: Int {
        didSet {
            defaults.set(reminderHour, forKey: Key.reminderHour)
            guard !suppressReminderSideEffects else { return }
            Task { @MainActor in
                let ok = await ReminderService.apply(enabled: reminderEnabled, hour: reminderHour)
                if reminderEnabled && !ok {
                    suppressReminderSideEffects = true
                    reminderEnabled = false
                    suppressReminderSideEffects = false
                    reminderDeniedBanner = true
                } else if ok {
                    reminderDeniedBanner = false
                }
            }
        }
    }

    /// UI: show “open Settings” after notification permission deny.
    @Published var reminderDeniedBanner: Bool = false
    private var suppressReminderSideEffects = false

    /// Interface language (voice parsing stays RU-first).
    @Published var preferredLanguage: AppLanguage {
        didSet { defaults.set(preferredLanguage.rawValue, forKey: Key.language) }
    }

    /// Resolved light/dark for SwiftUI `@Environment(\.colorScheme)` after window overrides.
    /// When `appearance == .system`, mirrors the device trait (updated on apply / become-active).
    @Published private(set) var resolvedColorScheme: ColorScheme = .light

    /// App appearance: system / light / dark (`preferredColorScheme` + window UI style).
    @Published var appearance: AppAppearance {
        didSet {
            defaults.set(appearance.rawValue, forKey: Key.appearance)
            // `preferredColorScheme(nil)` alone does not clear a prior Light/Dark override
            // on the hosting window — Settings/sheets stay stuck until leave/re-enter.
            guard publishesAppearanceSideEffects else { return }
            refreshResolvedColorScheme()
        }
    }

    /// Soft Social-Impact tone for limit notices and over-plan cues (default on).
    @Published var calmModeEnabled: Bool {
        didSet { defaults.set(calmModeEnabled, forKey: Key.calmModeEnabled) }
    }

    /// Skip window/trait work while restoring stored prefs in `init`.
    private var publishesAppearanceSideEffects = false
    /// Skip KVS push while loading from disk / remote mirror.
    private var suppressMirrorPush = true

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let snapshot = Self.readMirroredSnapshot(from: defaults)
        let lock = defaults.bool(forKey: Key.lockEnabled)
        let reminderOn = defaults.bool(forKey: Key.reminderEnabled)
        let liveActivityOn = defaults.bool(forKey: Key.liveActivityEnabled)
        let hourStored = defaults.object(forKey: Key.reminderHour) as? Int
        let hour = hourStored ?? 21
        let language = AppLanguage.parse(defaults.string(forKey: Key.language))
        let appearanceValue = AppAppearance.parse(defaults.string(forKey: Key.appearance))
        let calmMode: Bool
        if defaults.object(forKey: Key.calmModeEnabled) != nil {
            calmMode = defaults.bool(forKey: Key.calmModeEnabled)
        } else {
            calmMode = true
        }

        let done: Bool
        if defaults.object(forKey: Key.onboardingDone) != nil {
            done = defaults.bool(forKey: Key.onboardingDone)
        } else {
            // Upgrade path: users who already picked currencies skip the new one-screen intro.
            let returningUser = defaults.object(forKey: "app.currency.display") != nil
                || defaults.object(forKey: "app.currency.entry") != nil
                || defaults.object(forKey: "app.currency.code") != nil
            done = returningUser
            defaults.set(done, forKey: Key.onboardingDone)
        }

        // Assign all stored properties only after locals are ready (Swift init ordering).
        suppressMirrorPush = true
        budgetEnabled = snapshot.budgetEnabled
        budgetAmount = snapshot.budgetAmount
        budgetCurrency = snapshot.budgetCurrency
        categoryBudgets = snapshot.categoryBudgets
        accountBudgets = snapshot.accountBudgets
        accountLimits = snapshot.accountLimits
        limitNoticesEnabled = snapshot.limitNoticesEnabled
        lockEnabled = lock
        preferiCloudSync = snapshot.preferiCloudSync
        reminderEnabled = reminderOn
        liveActivityEnabled = liveActivityOn
        reminderHour = max(0, min(23, hour))
        preferredLanguage = language
        appearance = appearanceValue
        calmModeEnabled = calmMode
        onboardingDone = done
        publishesAppearanceSideEffects = true
        suppressMirrorPush = false
        // Init assigns before scenes may exist; apply again from AppRootHost.onAppear.
        refreshResolvedColorScheme()

        NotificationCenter.default.addObserver(
            forName: .checkMoneyUbiquitousSettingsDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.reloadMirroredFromUserDefaults()
            }
        }
    }

    /// Settings «Delete all data» — clear budgets / limits (mirrored to iCloud KVS).
    /// Keeps language, theme, lock, and reminder prefs on this device.
    func resetLedgerRelatedPreferences() {
        budgetEnabled = false
        budgetAmount = 0
        categoryBudgets = [:]
        accountBudgets = [:]
        accountLimits = [:]
        reminderDeniedBanner = false
    }

    /// Reload mirrored budget / limit prefs after KVS pull (keeps UI in sync).
    func reloadMirroredFromUserDefaults() {
        let snapshot = Self.readMirroredSnapshot(from: defaults)
        suppressMirrorPush = true
        if budgetEnabled != snapshot.budgetEnabled { budgetEnabled = snapshot.budgetEnabled }
        if budgetAmount != snapshot.budgetAmount { budgetAmount = snapshot.budgetAmount }
        if budgetCurrency != snapshot.budgetCurrency { budgetCurrency = snapshot.budgetCurrency }
        if categoryBudgets != snapshot.categoryBudgets { categoryBudgets = snapshot.categoryBudgets }
        if accountBudgets != snapshot.accountBudgets { accountBudgets = snapshot.accountBudgets }
        if accountLimits != snapshot.accountLimits { accountLimits = snapshot.accountLimits }
        if limitNoticesEnabled != snapshot.limitNoticesEnabled {
            limitNoticesEnabled = snapshot.limitNoticesEnabled
        }
        if preferiCloudSync != snapshot.preferiCloudSync {
            preferiCloudSync = snapshot.preferiCloudSync
        }
        suppressMirrorPush = false
    }

    private struct MirroredSnapshot {
        var budgetEnabled: Bool
        var budgetAmount: Double
        var budgetCurrency: AppCurrency
        var categoryBudgets: [String: Double]
        var accountBudgets: [String: Double]
        var accountLimits: [String: AccountLimitPrefs]
        var limitNoticesEnabled: Bool
        var preferiCloudSync: Bool
    }

    private static func readMirroredSnapshot(from defaults: UserDefaults) -> MirroredSnapshot {
        let enabled = defaults.bool(forKey: Key.budgetEnabled)
        // No silent 1000: missing key means unset (0) until the user enters a budget.
        let amount = defaults.object(forKey: Key.budgetAmount) == nil
            ? 0
            : max(0, defaults.double(forKey: Key.budgetAmount))
        let currency = AppCurrency.parse(defaults.string(forKey: Key.budgetCurrency))
        let preferCloud = defaults.bool(forKey: Key.iCloudPrefer)

        let cats: [String: Double]
        if let data = defaults.data(forKey: Key.categoryBudgets),
           let decoded = try? JSONDecoder().decode([String: Double].self, from: data) {
            cats = decoded
        } else {
            cats = [:]
        }

        let accountCaps: [String: Double]
        if let data = defaults.data(forKey: Key.accountBudgets),
           let decoded = try? JSONDecoder().decode([String: Double].self, from: data) {
            accountCaps = decoded
        } else {
            accountCaps = [:]
        }

        var limits: [String: AccountLimitPrefs]
        if let data = defaults.data(forKey: Key.accountLimits),
           let decoded = try? JSONDecoder().decode([String: AccountLimitPrefs].self, from: data) {
            limits = decoded
        } else {
            limits = [:]
            for (id, cap) in accountCaps where cap > 0 {
                limits[id] = AccountLimitPrefs(
                    amount: cap,
                    alertThreshold: min(200, cap),
                    countTransfers: false,
                    alertsEnabled: true
                )
            }
        }

        let limitNotices: Bool
        if defaults.object(forKey: Key.limitNoticesEnabled) != nil {
            limitNotices = defaults.bool(forKey: Key.limitNoticesEnabled)
        } else {
            limitNotices = true
        }

        return MirroredSnapshot(
            budgetEnabled: enabled,
            budgetAmount: amount,
            budgetCurrency: currency,
            categoryBudgets: cats,
            accountBudgets: accountCaps,
            accountLimits: limits,
            limitNoticesEnabled: limitNotices,
            preferiCloudSync: preferCloud
        )
    }

    /// Clear/force window UI style, then publish a concrete light/dark for SwiftUI trees
    /// (Settings / sheets / AtmosphereBackground) so Light↔System↔Dark never sticks.
    /// Skips `@Published` writes when the scheme is unchanged to avoid EnvironmentObject churn
    /// that can tear down LaunchWowOverlay mid-sequence (black canvas stuck on `.cold`).
    @MainActor
    func refreshResolvedColorScheme() {
        AppAppearance.applyToAllWindows(appearance)
        let next: ColorScheme
        switch appearance {
        case .light:
            next = .light
        case .dark:
            next = .dark
        case .system:
            next = AppAppearance.systemResolvedColorScheme()
        }
        guard resolvedColorScheme != next else { return }
        resolvedColorScheme = next
    }

    func categoryBudget(for id: String) -> Double? {
        guard let value = categoryBudgets[id], value > 0 else { return nil }
        return value
    }

    func setCategoryBudget(_ amount: Double?, for id: String) {
        var next = categoryBudgets
        if let amount, amount > 0 {
            next[id] = amount
        } else {
            next.removeValue(forKey: id)
        }
        categoryBudgets = next
    }

    func accountBudget(for id: String) -> Double? {
        guard let value = accountBudgets[id], value > 0 else { return nil }
        return value
    }

    func setAccountBudget(_ amount: Double?, for id: String) {
        var next = accountBudgets
        if let amount, amount > 0 {
            next[id] = amount
        } else {
            next.removeValue(forKey: id)
        }
        accountBudgets = next
    }

    func accountLimit(for id: String) -> AccountLimitPrefs? {
        guard let prefs = accountLimits[id], prefs.amount > 0 else { return nil }
        return prefs
    }

    func setAccountLimit(_ prefs: AccountLimitPrefs?, for id: String) {
        var next = accountLimits
        if let prefs, prefs.amount > 0 {
            next[id] = prefs
            // Re-arm on every save so already-over remaining can notify after a re-edit
            // (sticky fired flags from toast-only builds otherwise muted the month).
            AccountLimitService.clearFireState(for: id)
        } else {
            next.removeValue(forKey: id)
            AccountLimitService.clearFireState(for: id)
        }
        accountLimits = next
        // Keep legacy map roughly in sync for older readers.
        setAccountBudget(prefs?.amount, for: id)
    }

    private func persistCategoryBudgets() {
        if let data = try? JSONEncoder().encode(categoryBudgets) {
            defaults.set(data, forKey: Key.categoryBudgets)
            guard !suppressMirrorPush else { return }
            UbiquitousSettingsMirror.pushUserDefaultsKey(Key.categoryBudgets)
        }
    }

    private func persistAccountBudgets() {
        if let data = try? JSONEncoder().encode(accountBudgets) {
            defaults.set(data, forKey: Key.accountBudgets)
            guard !suppressMirrorPush else { return }
            UbiquitousSettingsMirror.pushUserDefaultsKey(Key.accountBudgets)
        }
    }

    private func persistAccountLimits() {
        if let data = try? JSONEncoder().encode(accountLimits) {
            defaults.set(data, forKey: Key.accountLimits)
            guard !suppressMirrorPush else { return }
            UbiquitousSettingsMirror.pushUserDefaultsKey(Key.accountLimits)
        }
    }
}

/// Monthly spend cap for one account (amounts in that account's currency).
struct AccountLimitPrefs: Codable, Equatable {
    /// Calendar-month expense cap.
    var amount: Double
    /// Notify when remaining limit hits this value (preset often 200).
    var alertThreshold: Double
    /// When false, goal/debt transfer expenses do not count toward the cap.
    var countTransfers: Bool
    /// Per-limit alert preference (also gated by Settings master switch).
    var alertsEnabled: Bool

    static let defaultThreshold: Double = 200

    static func make(
        amount: Double,
        alertThreshold: Double = defaultThreshold,
        countTransfers: Bool = false,
        alertsEnabled: Bool = true
    ) -> AccountLimitPrefs {
        let capped = amount > 0 ? min(max(0, alertThreshold), amount) : max(0, alertThreshold)
        return AccountLimitPrefs(
            amount: amount,
            alertThreshold: capped,
            countTransfers: countTransfers,
            alertsEnabled: alertsEnabled
        )
    }
}

/// Persisted appearance preference for `preferredColorScheme`.
enum AppAppearance: String, CaseIterable, Identifiable, Codable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .system: return "settings.appearance.system"
        case .light: return "settings.appearance.light"
        case .dark: return "settings.appearance.dark"
        }
    }

    /// Theme label in the active in-app language (never device locale).
    var menuTitle: String { L10n.string(titleKey) }

    /// `nil` follows the system setting (SwiftUI). Pair with `applyToAllWindows` for UIKit.
    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    /// Explicit UIKit style — `.unspecified` clears Light/Dark overrides immediately.
    var userInterfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }

    static func parse(_ raw: String?) -> AppAppearance {
        guard let raw, let value = AppAppearance(rawValue: raw) else { return .system }
        return value
    }

    /// Device / window trait after overrides are cleared (for `appearance == .system`).
    @MainActor
    static func systemResolvedColorScheme() -> ColorScheme {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            if let key = windowScene.windows.first(where: \.isKeyWindow)
                ?? windowScene.windows.first
            {
                return key.traitCollection.userInterfaceStyle == .dark ? .dark : .light
            }
            if windowScene.traitCollection.userInterfaceStyle == .dark {
                return .dark
            }
            if windowScene.traitCollection.userInterfaceStyle == .light {
                return .light
            }
        }
        return UITraitCollection.current.userInterfaceStyle == .dark ? .dark : .light
    }

    /// Force every connected window + presented VCs onto this style.
    /// Avoids synchronous `layoutIfNeeded()` — that re-entered SwiftUI during launch and
    /// cancelled LaunchWow's timeline while leaving `phase == .cold` (black screen).
    @MainActor
    static func applyToAllWindows(_ appearance: AppAppearance) {
        let style = appearance.userInterfaceStyle
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                let changed = window.overrideUserInterfaceStyle != style
                // Always assign — skipping equal values can leave SwiftUI stale on Light→System.
                window.overrideUserInterfaceStyle = style
                propagate(style, from: window.rootViewController)
                if changed {
                    window.rootViewController?.setNeedsStatusBarAppearanceUpdate()
                    window.setNeedsLayout()
                }
            }
        }
    }

    @MainActor
    private static func propagate(_ style: UIUserInterfaceStyle, from controller: UIViewController?) {
        guard let controller else { return }
        controller.overrideUserInterfaceStyle = style
        for child in controller.children {
            propagate(style, from: child)
        }
        if let presented = controller.presentedViewController {
            propagate(style, from: presented)
        }
    }
}

extension View {
    /// Window override + SwiftUI preferred + forced `@Environment(\.colorScheme)` for immediate theme flips.
    /// Also pins brand teal tint so system controls never fall back to loud blue.
    func checkMoneyAppearance(_ settings: AppSettingsStore) -> some View {
        preferredColorScheme(settings.appearance.preferredColorScheme)
            .environment(\.colorScheme, settings.resolvedColorScheme)
            .tint(AppTheme.accent)
    }
}

enum PaymentMethod: String, CaseIterable, Identifiable, Codable {
    case unspecified = ""
    case cash
    case card

    var id: String { rawValue.isEmpty ? "unspecified" : rawValue }

    var title: String {
        switch self {
        case .unspecified: return L10n.string("payment.unspecified")
        case .cash: return L10n.string("payment.cash")
        case .card: return L10n.string("payment.card")
        }
    }

    var symbolName: String {
        switch self {
        case .unspecified: return "questionmark.circle"
        case .cash: return "banknote"
        case .card: return "creditcard"
        }
    }

    static func parse(_ raw: String?) -> PaymentMethod {
        guard let raw, let value = PaymentMethod(rawValue: raw) else { return .unspecified }
        return value
    }
}
