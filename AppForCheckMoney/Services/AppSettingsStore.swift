import Foundation
import Combine
import SwiftUI
import UIKit

/// Lightweight preferences (budget, lock, onboarding). Not CloudKit-synced on Personal Team.
@MainActor
final class AppSettingsStore: ObservableObject {
    static let shared = AppSettingsStore()

    private let defaults: UserDefaults
    private enum Key {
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
    }

    @Published var budgetEnabled: Bool {
        didSet { defaults.set(budgetEnabled, forKey: Key.budgetEnabled) }
    }

    /// Monthly spend limit in `budgetCurrency` (display-side comparison uses conversion).
    @Published var budgetAmount: Double {
        didSet { defaults.set(budgetAmount, forKey: Key.budgetAmount) }
    }

    @Published var budgetCurrency: AppCurrency {
        didSet { defaults.set(budgetCurrency.rawValue, forKey: Key.budgetCurrency) }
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
        didSet { defaults.set(limitNoticesEnabled, forKey: Key.limitNoticesEnabled) }
    }

    @Published var lockEnabled: Bool {
        didSet { defaults.set(lockEnabled, forKey: Key.lockEnabled) }
    }

    @Published var onboardingDone: Bool {
        didSet { defaults.set(onboardingDone, forKey: Key.onboardingDone) }
    }

    /// User wants CloudKit when available (paid team). Default off for Personal Team safety.
    @Published var preferiCloudSync: Bool {
        didSet { defaults.set(preferiCloudSync, forKey: Key.iCloudPrefer) }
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
                }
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

    /// App appearance: system / light / dark (`preferredColorScheme` + window UI style).
    @Published var appearance: AppAppearance {
        didSet {
            defaults.set(appearance.rawValue, forKey: Key.appearance)
            // `preferredColorScheme(nil)` alone does not clear a prior Light/Dark override
            // on the hosting window — Settings/sheets stay stuck until relaunch.
            AppAppearance.applyToAllWindows(appearance)
        }
    }

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let enabled = defaults.bool(forKey: Key.budgetEnabled)
        let storedAmount = defaults.double(forKey: Key.budgetAmount)
        let amount = storedAmount > 0 ? storedAmount : 1000
        let currency = AppCurrency.parse(defaults.string(forKey: Key.budgetCurrency))
        let lock = defaults.bool(forKey: Key.lockEnabled)
        let preferCloud = defaults.bool(forKey: Key.iCloudPrefer)
        let reminderOn = defaults.bool(forKey: Key.reminderEnabled)
        let hourStored = defaults.object(forKey: Key.reminderHour) as? Int
        let hour = hourStored ?? 21
        let language = AppLanguage.parse(defaults.string(forKey: Key.language))
        let appearanceValue = AppAppearance.parse(defaults.string(forKey: Key.appearance))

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
            // Migrate flat legacy caps into structured prefs (threshold default 200).
            for (id, cap) in accountCaps where cap > 0 {
                limits[id] = AccountLimitPrefs(
                    amount: cap,
                    alertThreshold: min(200, cap),
                    countTransfers: true,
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
        budgetEnabled = enabled
        budgetAmount = amount
        budgetCurrency = currency
        categoryBudgets = cats
        accountBudgets = accountCaps
        accountLimits = limits
        limitNoticesEnabled = limitNotices
        lockEnabled = lock
        preferiCloudSync = preferCloud
        reminderEnabled = reminderOn
        reminderHour = max(0, min(23, hour))
        preferredLanguage = language
        appearance = appearanceValue
        onboardingDone = done
        // Init assigns before scenes may exist; apply again from AppRootHost.onAppear.
        AppAppearance.applyToAllWindows(appearanceValue)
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
        let previous = accountLimits[id]
        var next = accountLimits
        if let prefs, prefs.amount > 0 {
            next[id] = prefs
            // Editing amount / threshold resets once-per-month fire flags for that limit.
            if previous.map({ AccountLimitService.prefsSignature($0) })
                != AccountLimitService.prefsSignature(prefs)
            {
                AccountLimitService.clearFireState(for: id)
            }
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
        }
    }

    private func persistAccountBudgets() {
        if let data = try? JSONEncoder().encode(accountBudgets) {
            defaults.set(data, forKey: Key.accountBudgets)
        }
    }

    private func persistAccountLimits() {
        if let data = try? JSONEncoder().encode(accountLimits) {
            defaults.set(data, forKey: Key.accountLimits)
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
        countTransfers: Bool = true,
        alertsEnabled: Bool = true
    ) -> AccountLimitPrefs {
        AccountLimitPrefs(
            amount: amount,
            alertThreshold: max(0, alertThreshold),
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

    /// Force every connected window (and thus presented sheets) onto this style.
    @MainActor
    static func applyToAllWindows(_ appearance: AppAppearance) {
        let style = appearance.userInterfaceStyle
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                if window.overrideUserInterfaceStyle != style {
                    window.overrideUserInterfaceStyle = style
                }
            }
        }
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
