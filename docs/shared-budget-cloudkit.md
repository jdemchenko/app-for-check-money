# Shared budget (CloudKit CKShare)

## Decision

SwiftData `ModelConfiguration.CloudKitDatabase` supports only `.automatic`, `.private`, and `.none` - **no shared database**. Cross-Apple-ID sharing therefore uses a **separate** CloudKit stack:

| Layer | Storage |
| --- | --- |
| Private ledger | SwiftData + CloudKit **private** DB (unchanged) |
| Shared budget MVP | Custom zone + `CKShare` + `UICloudSharingController` (`CMSharedBudget`, `CMSharedTxn`, `CMSharedGoal`) |
| Local cache | Application Support JSON (`SharedBudgetService`) |

SwiftData schema changes are **additive only** on `MoneySpace` (optional/default share mirrors). Existing private records are not rewritten.

**One iCloud container for everything:** `iCloud.com.jdemchenko.CheckMoney`. Private sync and family CKShare use the same container (private DB vs shared DB). Do not create a second container for "совместного пользования".

## Target entitlements matrix

| Target | Bundle ID | CloudKit / iCloud container | App Groups | Other |
| --- | --- | --- | --- | --- |
| AppForCheckMoney (iPhone) | `com.jdemchenko.CheckMoney` | **Yes** - `iCloud.com.jdemchenko.CheckMoney` | **No** | `aps-environment`, KVS, keychain |
| CheckMoneyPhoneWidgets (widgets + Live Activity + Control Center) | `com.jdemchenko.CheckMoney.widgets` | **No** | **No** | keychain only |
| CheckMoneyWatch | `com.jdemchenko.CheckMoney.watchkitapp` | **No** (WatchConnectivity) | **No** | empty entitlements |
| CheckMoneyWatchWidgets | `com.jdemchenko.CheckMoney.watchkitapp.widgets` | **No** | **No** | empty entitlements |

There is **no** separate Intents / SiriKit extension target - App Intents run in the iPhone app process (inherit CloudKit). Watch dictate intents run in the watch app (no CloudKit).

Watch / widgets **without CloudKit** is intentional: they do not open the shared CloudKit database. Do not add `com.apple.developer.icloud-container-identifiers` to those targets "for completeness" - it would require App ID capability changes and is unused.

App Groups (`com.apple.security.application-groups` / `group.*`) are **not** used. Widget snapshots use Keychain Sharing.

## Entitlements / Info (iPhone app)

- `com.apple.developer.icloud-services` = CloudKit
- `com.apple.developer.icloud-container-identifiers` = `iCloud.com.jdemchenko.CheckMoney`
- `com.apple.developer.ubiquity-kvstore-identifier` = `$(TeamIdentifierPrefix)$(CFBundleIdentifier)`
- `UIBackgroundModes` = `remote-notification`
- `CKSharingSupported` = `true` so iOS routes share invitations into the app (`AppDelegate.userDidAcceptCloudKitShareWith`)
- `ModelConfiguration(..., cloudKitDatabase: .private("iCloud.com.jdemchenko.CheckMoney"))` in `DataStore.makeContainer()`

## Developer Portal / CloudKit Dashboard (Ivan)

### App IDs (Identifiers)

1. Open [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list) → Identifiers.
2. **`com.jdemchenko.CheckMoney`** (iPhone):
   - iCloud **ON**
   - CloudKit checked
   - Containers: **`iCloud.com.jdemchenko.CheckMoney`** selected (only this one)
   - Push Notifications capable (for `remote-notification` / CloudKit silent push)
   - Key-value storage OK (matches KVS entitlement)
3. **`com.jdemchenko.CheckMoney.widgets`**: CloudKit / iCloud container **OFF** (keychain sharing only).
4. **`com.jdemchenko.CheckMoney.watchkitapp`**: CloudKit / iCloud container **OFF**.
5. **`com.jdemchenko.CheckMoney.watchkitapp.widgets`**: CloudKit / iCloud container **OFF**.
6. Confirm paid team (`3G9UZZBWW9`) owns the container - not a leftover Personal Team container.

### CloudKit Console schema

1. Open [CloudKit Console](https://icloud.developer.apple.com/) → container `iCloud.com.jdemchenko.CheckMoney`.
2. After first Debug create of a shared budget / family goal on device, confirm Development schema has record types:
   - `CMSharedBudget` (root)
   - `CMSharedTxn` (shared transactions)
   - **`CMSharedGoal`** (family savings goal - additive; fields: `goalId`, `budgetId`, `name`, `targetAmount`, `currentAmount`, `note`, `createdByDisplay`, `isCompleted`, `createdAt`, `updatedAt`)
3. Also ensure private SwiftData / Core Data zone types exist in Development (created lazily on first save).
4. **Deploy Schema Changes** to Production before TestFlight / App Store - same process for private zone **and** shared types. **Must include `CMSharedGoal`.**
5. Two Apple IDs required to QA invite accept (owner + partner). Keep MacBook Air of Ulyana unused; Ivan Mac only with explicit permission.

## Privacy

Shared budget is opt-in and separate from the private ledger. Site privacy / support pages describe: invite-only visibility, no developer servers, stop/leave in Settings → Data → Shared budget.
