# Shared budget (CloudKit CKShare)

## Decision

SwiftData `ModelConfiguration.CloudKitDatabase` supports only `.automatic`, `.private`, and `.none` - **no shared database**. Cross-Apple-ID sharing therefore uses a **separate** CloudKit stack:

| Layer | Storage |
| --- | --- |
| Private ledger | SwiftData + CloudKit **private** DB (unchanged) |
| Shared budget MVP | Custom zone + `CKShare` + `UICloudSharingController` (`CMSharedBudget`, `CMSharedTxn`, `CMSharedGoal`, `CMSharedAccount`) |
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
- `CKSharingSupported` = `true` so iOS routes share invitations into the app
- **Scene accept path (required):** with `UIApplicationSceneManifest`, implement `SceneDelegate.windowScene(_:userDidAcceptCloudKitShareWith:)` and cold-start `connectionOptions.cloudKitShareMetadata`. AppDelegate alone is **not** called when scenes are active.
- Accept uses `CKAcceptSharesOperation` on `metadata.containerIdentifier`, then `CKDatabaseSubscription` on `sharedCloudDatabase` + zone fetch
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

### CloudKit Console schema (Development → Production)

Container: `iCloud.com.jdemchenko.CheckMoney` (one container; private DB + shared DB).

#### A. Private ledger (SwiftData → `CD_*` in zone `com.apple.coredata.cloudkit.zone`)

| Record type | Source `@Model` | How it appears in Development |
| --- | --- | --- |
| `CD_MoneyTransaction` | `MoneyTransaction` | Add any expense/income (or wait for seed/recurring) |
| `CD_MoneyCategory` | `MoneyCategory` | First launch seed / edit categories |
| `CD_RecurringRule` | `RecurringRule` | Create one recurring rule in Settings |
| `CD_MoneyAccount` | `MoneyAccount` | Seed cash account after first import settles |
| `CD_MoneyGoal` | `MoneyGoal` | Create a personal savings goal |
| `CD_MoneyDebt` | `MoneyDebt` | Create a debt |
| `CD_MoneySpace` | `MoneySpace` | Seed private space (`space-private`) |

SwiftData field names in CloudKit are `CD_<property>` (for example `CD_id`, `CD_amount`). Core Data also creates system types (`CD_PG*` / mirroring metadata) - leave those alone.

Force-create private schema (Debug build, signed into iCloud, Development CloudKit):

1. Install Debug from Xcode on a device with iCloud.
2. Keep the app open until Settings → iCloud shows sync active / waiting finished (first import).
3. Confirm Home has categories + cash account (seed after import).
4. Add one manual transaction.
5. Create one recurring rule, one personal goal, one debt (Accounts / Goals / Debts).
6. CloudKit Console → Development → Data → Private Database → zone `com.apple.coredata.cloudkit.zone` - confirm each `CD_*` type exists under Schema.

#### B. Family share (custom zone `CMShare-<budgetId>`, not SwiftData)

| Record type | Fields written by code | How it appears in Development |
| --- | --- | --- |
| `CMSharedBudget` | `budgetId`, `name`, `currencyRaw`, `createdAt` | Settings → Data → Shared budget → Create |
| `cloudkit.share` | system CKShare | Created automatically with the budget root |
| `CMSharedTxn` | `transactionId`, `budgetId`, `amount`, `typeRaw`, `note`, `date`, `categoryName`, `createdByDisplay`, `accountId` (optional), `linkedGoalId` (optional, contribute link; omit when nil / Production without Deploy) | Add one shared transaction in Spaces / Shared budget UI; contribute stamps `linkedGoalId` |
| `CMSharedGoal` | `goalId`, `budgetId`, `name`, `targetAmount`, `currentAmount`, `note`, `createdByDisplay`, `isCompleted`, `createdAt`, `updatedAt` | Create one family goal and optionally contribute |
| `CMSharedAccount` | `accountId`, `budgetId`, `name`, `openingBalance`, `currencyRaw`, `createdByDisplay`, `createdAt`, `updatedAt`, `symbolName` (optional; omit when empty / Production without Deploy; decode defaults to `banknote`) | Create one shared wallet in Shared budget UI |

**Hierarchy:** every `CMSharedTxn` / `CMSharedGoal` / `CMSharedAccount` must set CloudKit `parent` to the `CMSharedBudget` root. Without parent, records stay owner-private and are invisible to participants.

Force-create shared schema (same Debug session):

1. Settings → Data → Shared budget → create budget (writes `CMSharedBudget` + `cloudkit.share`).
2. Add one shared expense/income (writes `CMSharedTxn`).
3. Create one family shared goal (writes `CMSharedGoal`).
4. Create one shared account (writes `CMSharedAccount`).
5. Console → Development → Schema: all four `CM*` types present.

#### Invite sheet (`UICloudSharingController`)

- Create path saves **root + CKShare in one** `CKModifyRecordsOperation` and keeps the **server-returned** `CKShare` so `share.url` is set (Copy Link needs it).
- Before Manage access / Invite, `ensureOwnerShareReady` refetches (and re-saves root+share if `url` is still nil).
- Sheet uses `UICloudSharingController(share:container:)` with the **same** container `iCloud.com.jdemchenko.CheckMoney`, `availablePermissions` including `.allowPrivate` / `.allowPublic`, title from `CKShare.SystemFieldKey.title`.
- `preparationHandler` is for first create-without-prior-save; this app saves the share first, then presents the saved-share initializer.
- Sheet save failures and CloudKit pull errors map to human copy (`SharedCloudKitError`) plus DEBUG `CKError.code` logs - same root causes as the status card.

#### C. Indexes (Dashboard → Schema → each record type → Indexes)

App runtime uses zone fetch / record ID for share data (no custom `CKQuery`), but Console queries and some CloudKit tooling need indexes. Enable at least:

| Record type | Index | Queryable | Sortable |
| --- | --- | --- | --- |
| Every `CD_*` and every `CM*` type | `recordName` | **Yes** | no |
| `CMSharedTxn` | `date` | Yes | **Yes** (optional, helps Console) |
| `CMSharedTxn` | `budgetId` | Yes | no (optional) |
| `CMSharedGoal` | `budgetId` | Yes | no (optional) |
| `CMSharedGoal` | `updatedAt` | Yes | **Yes** (optional) |
| `CMSharedAccount` | `budgetId` | Yes | no (optional) |
| `CMSharedAccount` | `updatedAt` | Yes | **Yes** (optional) |
| `CD_MoneyTransaction` | `CD_date` | Yes | **Yes** (optional) |

If Console says `recordName is not marked queryable` on an empty query - add the `recordName` Queryable index, then retry. That message alone is not a sync bug.

#### D. Deploy Schema Changes → Production

1. Confirm Development Schema lists **all** of: `CD_MoneyTransaction`, `CD_MoneyCategory`, `CD_RecurringRule`, `CD_MoneyAccount`, `CD_MoneyGoal`, `CD_MoneyDebt`, `CD_MoneySpace`, `CMSharedBudget`, `CMSharedTxn`, **`CMSharedGoal`**, **`CMSharedAccount`**, plus `cloudkit.share`.
2. CloudKit Console → Schema → **Deploy Schema Changes…** → Production.
3. Do this **before** any TestFlight / App Store build that should sync or share. Production TestFlight does not see Development-only types.
4. QA with two Apple IDs (owner + partner) on Production builds. Keep Ulyana Mac unused; Ivan Mac only with explicit permission.

## Privacy

Shared budget is opt-in and separate from the private ledger. Site privacy / support pages describe: invite-only visibility, no developer servers, stop/leave in Settings → Data → Shared budget.
