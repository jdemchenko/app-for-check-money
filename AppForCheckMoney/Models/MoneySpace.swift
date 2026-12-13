import Foundation
import SwiftData

/// Ledger scope. Default is a private space (syncs via CloudKit private DB).
/// Shared / family budget uses a separate CloudKit CKShare stack (`SharedBudgetService`);
/// these additive fields only mirror share metadata for Settings / discovery.
@Model
final class MoneySpace {
    var id: String = ""
    var name: String = ""
    /// `private` | `shared`
    var kindRaw: String = SpaceKind.privateSpace.rawValue
    var createdAt: Date = Date()
    /// Legacy placeholder invite token (kept for additive CloudKit compatibility).
    var inviteCode: String?
    /// Additive CloudKit-safe mirrors for family share (empty = none).
    var shareStatusRaw: String = ""
    var shareRecordName: String = ""
    var shareZoneName: String = ""
    var shareRoleRaw: String = ""
    var shareURLString: String?

    init(
        id: String = UUID().uuidString,
        name: String,
        kind: SpaceKind = .privateSpace,
        createdAt: Date = .now,
        inviteCode: String? = nil,
        shareStatusRaw: String = "",
        shareRecordName: String = "",
        shareZoneName: String = "",
        shareRoleRaw: String = "",
        shareURLString: String? = nil
    ) {
        self.id = id
        self.name = name
        self.kindRaw = kind.rawValue
        self.createdAt = createdAt
        self.inviteCode = inviteCode
        self.shareStatusRaw = shareStatusRaw
        self.shareRecordName = shareRecordName
        self.shareZoneName = shareZoneName
        self.shareRoleRaw = shareRoleRaw
        self.shareURLString = shareURLString
    }

    var kind: SpaceKind {
        get { SpaceKind(rawValue: kindRaw) ?? .privateSpace }
        set { kindRaw = newValue.rawValue }
    }

    var isSharedPlaceholder: Bool { kind == .shared }

    /// Clears additive share mirrors after a missing `CMShare-*` zone (Dev reset / stop sharing).
    /// Does not delete the space row or any private ledger data.
    func clearShareMirrors() {
        shareStatusRaw = ""
        shareRecordName = ""
        shareZoneName = ""
        shareRoleRaw = ""
        shareURLString = nil
        if kind == .shared {
            kind = .privateSpace
        }
    }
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
