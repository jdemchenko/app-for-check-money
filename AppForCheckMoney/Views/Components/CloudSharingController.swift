import SwiftUI
import CloudKit
import UIKit

/// Presents `UICloudSharingController` from the top-most UIKit VC.
/// Avoids a nested SwiftUI `.sheet` host (blank/black flash before and after the system UI).
@MainActor
enum CloudSharingPresenter {
    private static var session: CloudSharingSession?

    static var isPresenting: Bool { session != nil }

    static func present(
        share: CKShare,
        container: CKContainer,
        onShareUpdated: @escaping (CKShare?) -> Void,
        onFailed: ((Error) -> Void)? = nil,
        onInviteActivityCompleted: ((Bool) -> Void)? = nil,
        onDismiss: @escaping () -> Void
    ) {
        guard let host = topViewController() else {
            onFailed?(
                NSError(
                    domain: "SharedBudget",
                    code: 503,
                    userInfo: [NSLocalizedDescriptionKey: L10n.string("share.error.generic")]
                )
            )
            return
        }
        // Dismiss any leftover session before a fresh present (no double sheet).
        if session != nil {
            session?.tearDownWithoutCallbacks()
            session = nil
        }

        let controller = UICloudSharingController(share: share, container: container)
        // Private family invite + optional public link; prefer read/write for partners.
        controller.availablePermissions = [
            .allowPrivate,
            .allowReadWrite,
            .allowReadOnly,
            .allowPublic,
        ]
        if let pop = controller.popoverPresentationController {
            pop.sourceView = host.view
            pop.sourceRect = CGRect(
                x: host.view.bounds.midX,
                y: host.view.bounds.midY,
                width: 1,
                height: 1
            )
        }

        let session = CloudSharingSession(
            share: share,
            onShareUpdated: onShareUpdated,
            onFailed: onFailed,
            onInviteActivityCompleted: onInviteActivityCompleted,
            onDismiss: {
                Self.session = nil
                onDismiss()
            }
        )
        Self.session = session
        controller.delegate = session
        controller.presentationController?.delegate = session
        host.present(controller, animated: true)
    }

    private static func topViewController(
        base: UIViewController? = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }?
            .rootViewController
    ) -> UIViewController? {
        if let nav = base as? UINavigationController {
            return topViewController(base: nav.visibleViewController)
        }
        if let tab = base as? UITabBarController {
            return topViewController(base: tab.selectedViewController)
        }
        if let presented = base?.presentedViewController {
            return topViewController(base: presented)
        }
        return base
    }
}

/// Retained while `UICloudSharingController` is on screen.
@MainActor
final class CloudSharingSession: NSObject, UICloudSharingControllerDelegate, UIAdaptivePresentationControllerDelegate {
    private var share: CKShare
    private var onShareUpdated: ((CKShare?) -> Void)?
    private var onFailed: ((Error) -> Void)?
    private var onInviteActivityCompleted: ((Bool) -> Void)?
    private var onDismiss: (() -> Void)?
    private var didFinish = false
    /// True after the system controller reports a share save while presented (Add People / link publish).
    private var sawSaveWhilePresented = false

    init(
        share: CKShare,
        onShareUpdated: @escaping (CKShare?) -> Void,
        onFailed: ((Error) -> Void)?,
        onInviteActivityCompleted: ((Bool) -> Void)?,
        onDismiss: @escaping () -> Void
    ) {
        self.share = share
        self.onShareUpdated = onShareUpdated
        self.onFailed = onFailed
        self.onInviteActivityCompleted = onInviteActivityCompleted
        self.onDismiss = onDismiss
    }

    func tearDownWithoutCallbacks() {
        onShareUpdated = nil
        onFailed = nil
        onInviteActivityCompleted = nil
        onDismiss = nil
        didFinish = true
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        finish(updated: share, stopped: false)
    }

    func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
        SharedCloudKitError.logCloudKit(error)
        onFailed?(error)
        if let updated = csc.share {
            share = updated
            onShareUpdated?(updated)
        }
    }

    func itemTitle(for csc: UICloudSharingController) -> String? {
        (csc.share?[CKShare.SystemFieldKey.title] as? String)
            ?? L10n.string("share.defaultName")
    }

    func itemType(for csc: UICloudSharingController) -> String? {
        L10n.string("share.title")
    }

    func itemThumbnailData(for csc: UICloudSharingController) -> Data? {
        csc.share?[CKShare.SystemFieldKey.thumbnailImageData] as? Data
    }

    func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) {
        if let updated = csc.share {
            share = updated
            onShareUpdated?(updated)
        }
        sawSaveWhilePresented = true
        // DidSaveShare fires for Add People and some link publishes; treat as an offered invite
        // only when a non-owner participant exists or a save happened after present.
        let others = (csc.share?.participants ?? []).filter { $0.role != .owner }
        let hasInvitee = others.contains {
            $0.acceptanceStatus == .pending || $0.acceptanceStatus == .accepted
        }
        if hasInvitee || sawSaveWhilePresented {
            // Only mark "sent" when CloudKit actually has a pending/accepted invitee.
            // Bare DidSaveShare (metadata) must not flip status — that was Ivan's false positive.
            if hasInvitee {
                onInviteActivityCompleted?(true)
            }
        }
    }

    func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) {
        finish(updated: nil, stopped: true)
    }

    private func finish(updated: CKShare?, stopped: Bool) {
        guard !didFinish else { return }
        didFinish = true
        if let updated {
            onShareUpdated?(updated)
        } else if stopped {
            onShareUpdated?(nil)
        } else {
            onShareUpdated?(share)
        }
        let callbacksDismiss = onDismiss
        onShareUpdated = nil
        onFailed = nil
        onInviteActivityCompleted = nil
        onDismiss = nil
        callbacksDismiss?()
    }
}
