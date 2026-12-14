import Foundation
import CloudKit
import OSLog

/// Maps CloudKit share / zone errors to short human copy and DEBUG logs.
enum SharedCloudKitError {
    private static let log = Logger(subsystem: "com.jdemchenko.CheckMoney", category: "SharedBudget")

    /// User-facing message; never a bare "Error" / "Ошибка".
    static func userMessage(for error: Error) -> String {
        logCloudKit(error)

        if let ck = error as? CKError {
            if let partial = messageFromPartialFailure(ck) {
                return partial
            }
            return message(forCode: ck.code)
        }

        let ns = error as NSError
        if ns.domain == CKError.errorDomain, let code = CKError.Code(rawValue: ns.code) {
            return message(forCode: code)
        }

        let raw = ns.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty || isUselessLabel(raw) {
            return L10n.string("share.error.generic")
        }
        return raw
    }

    /// True when the shared `CMShare-*` zone is gone (Dev reset, stop sharing, purge).
    static func isMissingZone(_ error: Error) -> Bool {
        if let code = primaryCode(from: error) {
            return code == .zoneNotFound || code == .userDeletedZone
        }
        return false
    }

    /// Production schema may lack additive fields (`linkedGoalId`) until Deploy.
    /// Narrow match only — broad CK codes caused false sticky degrade (V4-P1-UNKNOWN).
    static func isUnknownField(_ error: Error) -> Bool {
        if descriptionLooksLikeUnknownField(error) { return true }
        if let ck = error as? CKError,
           ck.code == .partialFailure,
           let nested = ck.partialErrorsByItemID?.values {
            for value in nested {
                if descriptionLooksLikeUnknownField(value) { return true }
            }
        }
        return false
    }

    private static func descriptionLooksLikeUnknownField(_ error: Error) -> Bool {
        let ns = error as NSError
        let pieces = [
            ns.localizedDescription,
            ns.userInfo[NSLocalizedFailureReasonErrorKey] as? String,
            ns.userInfo[NSLocalizedDescriptionKey] as? String,
            ns.userInfo["CKErrorDescription"] as? String,
        ]
        .compactMap { $0?.lowercased() }
        .joined(separator: " ")
        return pieces.contains("unknown field")
            || (pieces.contains("field") && pieces.contains("not found"))
            || pieces.contains("linkedgoalid")
            || pieces.contains("symbolname")
    }

    static func logCloudKit(_ error: Error) {
        let missing = isMissingZone(error)
        if let ck = error as? CKError {
            if missing {
                log.notice(
                    "CloudKit share zone gone code=\(ck.code.rawValue, privacy: .public) desc=\(ck.localizedDescription, privacy: .public)"
                )
            } else {
                log.error(
                    "CloudKit share error code=\(ck.code.rawValue, privacy: .public) desc=\(ck.localizedDescription, privacy: .public)"
                )
            }
            if let partial = ck.partialErrorsByItemID {
                for (key, nested) in partial {
                    let nestedCK = nested as? CKError
                    let nestedCode = nestedCK?.code.rawValue ?? (nested as NSError).code
                    if missing {
                        log.notice(
                            "CloudKit partial item=\(String(describing: key), privacy: .public) code=\(nestedCode, privacy: .public)"
                        )
                    } else {
                        log.error(
                            "CloudKit partial item=\(String(describing: key), privacy: .public) code=\(nestedCode, privacy: .public) desc=\(nested.localizedDescription, privacy: .public)"
                        )
                    }
                }
            }
            return
        }
        let ns = error as NSError
        if missing {
            log.notice(
                "Shared budget zone gone domain=\(ns.domain, privacy: .public) code=\(ns.code, privacy: .public)"
            )
        } else {
            log.error(
                "Shared budget error domain=\(ns.domain, privacy: .public) code=\(ns.code, privacy: .public) desc=\(ns.localizedDescription, privacy: .public)"
            )
        }
    }

    private static func primaryCode(from error: Error) -> CKError.Code? {
        if let ck = error as? CKError {
            if ck.code == .partialFailure,
               let nested = ck.partialErrorsByItemID?.values {
                for value in nested {
                    if let nestedCK = value as? CKError {
                        return nestedCK.code
                    }
                    let ns = value as NSError
                    if ns.domain == CKError.errorDomain,
                       let code = CKError.Code(rawValue: ns.code) {
                        return code
                    }
                }
            }
            return ck.code
        }
        let ns = error as NSError
        if ns.domain == CKError.errorDomain {
            return CKError.Code(rawValue: ns.code)
        }
        return nil
    }

    private static func messageFromPartialFailure(_ error: CKError) -> String? {
        guard error.code == .partialFailure,
              let nested = error.partialErrorsByItemID?.values
        else { return nil }
        for value in nested {
            if let ck = value as? CKError {
                return message(forCode: ck.code)
            }
            let ns = value as NSError
            if ns.domain == CKError.errorDomain, let code = CKError.Code(rawValue: ns.code) {
                return message(forCode: code)
            }
        }
        return L10n.string("share.error.generic")
    }

    private static func message(forCode code: CKError.Code) -> String {
        switch code {
        case .notAuthenticated, .managedAccountRestricted:
            return L10n.string("share.status.unavailable")
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .zoneBusy,
             .requestRateLimited, .serverResponseLost:
            return L10n.string("share.error.network")
        case .quotaExceeded:
            return L10n.string("share.error.quota")
        case .unknownItem, .invalidArguments, .serverRejectedRequest, .incompatibleVersion,
             .badDatabase, .missingEntitlement:
            return L10n.string("share.error.schema")
        case .zoneNotFound, .userDeletedZone:
            return L10n.string("share.error.missingZone")
        case .alreadyShared, .referenceViolation:
            return L10n.string("share.error.shareConflict")
        case .participantMayNeedVerification:
            return L10n.string("share.error.invite")
        default:
            return L10n.string("share.error.generic")
        }
    }

    private static func isUselessLabel(_ raw: String) -> Bool {
        let folded = raw.lowercased()
        return folded == "error"
            || folded == "ошибка"
            || folded == "памылка"
            || folded == "ckerror"
            || folded == "the operation couldn’t be completed."
            || folded == "the operation couldn't be completed."
    }
}
