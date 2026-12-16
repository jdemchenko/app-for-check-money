import Foundation

/// Release gates. Shared Budget stays in the tree so a later build can turn it back on
/// by flipping `sharedBudgetEnabled` to `true` and setting `CKSharingSupported` to true.
enum ProductFeatures {
    /// App Store 1.x: Spaces, CKShare, and voice-to-shared are not offered.
    /// Not a Settings toggle. Default false.
    static let sharedBudgetEnabled = false
}
