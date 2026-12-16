import Foundation

/// Where a voice expense lands: personal SwiftData ledger vs CloudKit shared budget.
/// Selection ids used in confirm pickers:
/// - personal account id (as-is)
/// - `__cm_shared__` — shared budget, no CMSharedAccount link
/// - `__cm_shared__:<uuid>` — shared budget booked onto a CMSharedAccount
enum VoiceLedgerDestination: Equatable {
    case personal(accountId: String)
    case shared(accountId: String?)

    static let sharedRootToken = "__cm_shared__"
    static let prefersSharedKey = "voice.ledger.prefersShared"
    static let lastSelectionKey = "voice.ledger.lastSelection"

    var isShared: Bool {
        if case .shared = self { return true }
        return false
    }

    /// Stable picker / binding id.
    var selectionId: String {
        switch self {
        case .personal(let accountId):
            return accountId
        case .shared(let accountId):
            guard let accountId, !accountId.isEmpty else { return Self.sharedRootToken }
            return Self.sharedAccountToken(accountId)
        }
    }

    static func sharedAccountToken(_ accountId: String) -> String {
        "\(sharedRootToken):\(accountId)"
    }

    static func isSharedSelection(_ id: String) -> Bool {
        id == sharedRootToken || id.hasPrefix("\(sharedRootToken):")
    }

    static func sharedAccountId(from selectionId: String) -> String? {
        guard selectionId.hasPrefix("\(sharedRootToken):") else { return nil }
        let id = String(selectionId.dropFirst(sharedRootToken.count + 1))
        return id.isEmpty ? nil : id
    }

    static func parse(_ selectionId: String) -> VoiceLedgerDestination {
        if selectionId == sharedRootToken {
            return .shared(accountId: nil)
        }
        if let accountId = sharedAccountId(from: selectionId) {
            return .shared(accountId: accountId)
        }
        return .personal(accountId: selectionId)
    }

    /// Last explicit picker choice (personal or shared).
    static var rememberedSelectionId: String? {
        UserDefaults.standard.string(forKey: lastSelectionKey)
    }

    static func remember(selectionId: String) {
        UserDefaults.standard.set(selectionId, forKey: lastSelectionKey)
        UserDefaults.standard.set(isSharedSelection(selectionId), forKey: prefersSharedKey)
    }

    static var prefersShared: Bool {
        get { UserDefaults.standard.bool(forKey: prefersSharedKey) }
        set { UserDefaults.standard.set(newValue, forKey: prefersSharedKey) }
    }

    /// Seed confirm / autosave when shared budget is (or is not) available.
    /// Spoken «в общий» / «shared» wins over Settings default when share is active.
    static func seedSelectionId(
        sharedActive: Bool,
        sharedAccounts: [SharedBudgetAccount],
        personalAccounts: [MoneyAccount],
        spokenAccountId: String?
    ) -> String {
        let offerShared = ProductFeatures.sharedBudgetEnabled && sharedActive
        if let spoken = spokenAccountId {
            if isSharedSelection(spoken) {
                if offerShared {
                    return resolvedSharedSelectionId(
                        preferred: spoken,
                        sharedAccounts: sharedAccounts
                    )
                }
            } else if personalAccounts.contains(where: { $0.id == spoken && !$0.isArchived }) {
                return spoken
            }
        }
        if offerShared, prefersShared {
            return resolvedSharedSelectionId(sharedAccounts: sharedAccounts)
        }
        if let remembered = rememberedSelectionId {
            if isSharedSelection(remembered) {
                if offerShared {
                    return resolvedSharedSelectionId(
                        preferred: remembered,
                        sharedAccounts: sharedAccounts
                    )
                }
            } else if personalAccounts.contains(where: { $0.id == remembered && !$0.isArchived }) {
                return remembered
            }
        }
        return AccountCatalog.primaryId(in: personalAccounts)
    }

    static func resolvedSharedSelectionId(
        preferred: String? = nil,
        sharedAccounts: [SharedBudgetAccount]
    ) -> String {
        if let preferred, isSharedSelection(preferred) {
            if preferred == sharedRootToken { return sharedRootToken }
            if let accountId = sharedAccountId(from: preferred),
               sharedAccounts.contains(where: { $0.id == accountId }) {
                return preferred
            }
        }
        if let remembered = rememberedSelectionId, isSharedSelection(remembered) {
            if remembered == sharedRootToken { return sharedRootToken }
            if let accountId = sharedAccountId(from: remembered),
               sharedAccounts.contains(where: { $0.id == accountId }) {
                return remembered
            }
        }
        if sharedAccounts.count == 1, let only = sharedAccounts.first {
            return sharedAccountToken(only.id)
        }
        return sharedRootToken
    }
}
