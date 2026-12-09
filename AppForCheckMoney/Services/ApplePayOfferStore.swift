import Foundation

/// One-shot first-launch Apple Pay / Wallet shortcut offer (non-blocking).
enum ApplePayOfferStore {
    private static let key = "applePay.offer.shown"

    static var hasBeenOffered: Bool {
        UserDefaults.standard.bool(forKey: key)
    }

    static func markOffered() {
        UserDefaults.standard.set(true, forKey: key)
    }

    /// After onboarding + splash; not stacked over other first-run sheets.
    static func shouldOffer(
        onboardingDone: Bool,
        launchWowCold: Bool,
        bareRublePending: Bool,
        initialBalancePending: Bool
    ) -> Bool {
        guard onboardingDone else { return false }
        guard !launchWowCold else { return false }
        guard !bareRublePending, !initialBalancePending else { return false }
        return !hasBeenOffered
    }
}
