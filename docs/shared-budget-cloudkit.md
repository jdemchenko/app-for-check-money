# Shared budget (CloudKit CKShare)

## Decision

SwiftData `ModelConfiguration.CloudKitDatabase` supports only `.automatic`, `.private`, and `.none` - **no shared database**. Cross-Apple-ID sharing therefore uses a **separate** CloudKit stack:

| Layer | Storage |
| --- | --- |
| Private ledger | SwiftData + CloudKit **private** DB (unchanged) |
| Shared budget MVP | Custom zone + `CKShare` + `UICloudSharingController` (`CMSharedBudget`, `CMSharedTxn`, `CMSharedGoal`) |
| Local cache | Application Support JSON (`SharedBudgetService`) |

SwiftData schema changes are **additive only** on `MoneySpace` (optional/default share mirrors). Existing private records are not rewritten.

## Entitlements / Info

Already present (no new entitlement key beyond CloudKit):

- `com.apple.developer.icloud-services` = CloudKit
- `com.apple.developer.icloud-container-identifiers` = `iCloud.com.jdemchenko.CheckMoney`
- `UIBackgroundModes` = `remote-notification`
- **New:** `CKSharingSupported` = `true` in `Info.plist` so iOS routes share invitations into the app (`AppDelegate.userDidAcceptCloudKitShareWith`)

## Developer Portal actions (Ivan)

1. Open [CloudKit Console](https://icloud.developer.apple.com/) → container `iCloud.com.jdemchenko.CheckMoney`.
2. After first Debug create of a shared budget / family goal on device, confirm Development schema has record types:
   - `CMSharedBudget` (root)
   - `CMSharedTxn` (shared transactions)
   - **`CMSharedGoal`** (family savings goal - additive; fields: `goalId`, `budgetId`, `name`, `targetAmount`, `currentAmount`, `note`, `createdByDisplay`, `isCompleted`, `createdAt`, `updatedAt`)
3. **Deploy Schema Changes** to Production before TestFlight / App Store - same process as the private SwiftData zone. **Must include `CMSharedGoal`.**
4. No extra App ID capability beyond existing iCloud / CloudKit / Push. Confirm the paid team (`3G9UZZBWW9` or the paid team ID once switched) owns the container.
5. Two Apple IDs required to QA invite accept (owner + partner).

## Privacy

Shared budget is opt-in and separate from the private ledger. Site privacy / support pages describe: invite-only visibility, no developer servers, stop/leave in Settings → Data → Shared budget.
