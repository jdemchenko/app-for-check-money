import SwiftUI

/// Soft Social-Impact tone for limit notices and over-plan cues.
/// Default on: no shame copy, no red alarms. Ads / trackers stay absent either way.
/// Nonisolated so AccountLimitService / notification helpers can resolve copy off MainActor.
enum CalmTone {
    enum LimitKind: String {
        case threshold
        case reached
        case exceeded
    }

    /// Reads the preference from UserDefaults (default on when unset).
    nonisolated static var isEnabled: Bool {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: AppSettingsKey.calmModeEnabled) != nil {
            return defaults.bool(forKey: AppSettingsKey.calmModeEnabled)
        }
        return true
    }

    nonisolated static func limitTitle(kind: LimitKind, calm: Bool = isEnabled) -> String {
        if calm {
            return L10n.string("limit.calm.noticeTitle")
        }
        return L10n.string("limit.noticeTitle")
    }

    nonisolated static func limitBody(
        kind: LimitKind,
        accountName: String,
        remaining: Double,
        limit: Double,
        currency: AppCurrency,
        calm: Bool = isEnabled
    ) -> String {
        let limitText = MoneyFormat.plainCurrency(limit, code: currency)
        let remainingText = MoneyFormat.plainCurrency(remaining, code: currency)
        switch kind {
        case .threshold:
            return String(
                format: L10n.string(calm ? "limit.calm.noticeBody" : "limit.noticeBody"),
                accountName,
                remainingText,
                limitText
            )
        case .reached:
            return String(
                format: L10n.string(calm ? "limit.calm.reachedBody" : "limit.reachedBody"),
                accountName,
                limitText
            )
        case .exceeded:
            return String(
                format: L10n.string(calm ? "limit.calm.exceededBody" : "limit.exceededBody"),
                accountName,
                limitText
            )
        }
    }

    nonisolated static func limitSymbol(kind: LimitKind, calm: Bool = isEnabled) -> String {
        if calm {
            switch kind {
            case .threshold: return "leaf"
            case .reached: return "flag"
            case .exceeded: return "arrow.triangle.2.circlepath"
            }
        }
        switch kind {
        case .threshold: return "bell"
        case .reached: return "exclamationmark.circle"
        case .exceeded: return "exclamationmark.triangle"
        }
    }

    /// Over-plan ink: soft accent in calm mode, semantic expense otherwise.
    static func overPlanInk(
        calm: Bool = isEnabled,
        differentiateWithoutColor: Bool,
        colorScheme: ColorScheme
    ) -> Color {
        if calm {
            if differentiateWithoutColor {
                return Color.primary.opacity(colorScheme == .dark ? 0.88 : 0.72)
            }
            return AppTheme.accent
        }
        return AppTheme.moneyInk(isIncome: false, differentiateWithoutColor: differentiateWithoutColor)
    }

    static func overPlanTrack(
        calm: Bool = isEnabled,
        differentiateWithoutColor: Bool,
        colorScheme: ColorScheme
    ) -> Color {
        if calm {
            if differentiateWithoutColor {
                return Color.primary.opacity(colorScheme == .dark ? 0.88 : 0.72)
            }
            return AppTheme.accent.opacity(colorScheme == .dark ? 0.70 : 0.80)
        }
        return AppTheme.trackValue(
            colorScheme,
            emphasized: true,
            differentiateWithoutColor: differentiateWithoutColor
        )
    }
}
