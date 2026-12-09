import Foundation
import SwiftData

/// Ledger scope. Default is a private space (syncs via CloudKit private DB).
/// Shared / family invite remains a UX shell (CKShare not wired yet).
@Model
final class MoneySpace {
    var id: String = ""
    var name: String = ""
    /// `private` | `shared` (shared is local-only placeholder; family CKShare later)
    var kindRaw: String = SpaceKind.privateSpace.rawValue
    var createdAt: Date = Date()
    /// Opaque invite token placeholder (family share not wired yet).
    var inviteCode: String?

    init(
        id: String = UUID().uuidString,
        name: String,
        kind: SpaceKind = .privateSpace,
        createdAt: Date = .now,
        inviteCode: String? = nil
    ) {
        self.id = id
        self.name = name
        self.kindRaw = kind.rawValue
        self.createdAt = createdAt
        self.inviteCode = inviteCode
    }

    var kind: SpaceKind {
        get { SpaceKind(rawValue: kindRaw) ?? .privateSpace }
        set { kindRaw = newValue.rawValue }
    }

    var isSharedPlaceholder: Bool { kind == .shared }
}

enum SpaceKind: String, Codable, CaseIterable, Identifiable {
    case privateSpace = "private"
    case shared = "shared"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .privateSpace: return L10n.string("space.private")
        case .shared: return L10n.string("space.shared")
        }
    }
}

enum SpaceIDs {
    static let privateDefault = "space-private"
}
