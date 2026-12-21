#!/usr/bin/env node
/**
 * Guards CKShare participant accept path (SceneDelegate + CKAcceptSharesOperation).
 * Without SceneDelegate, Open on an invite leaves Settings on "Not connected".
 * Run: node scripts/cloudkit-share-accept-selftest.mjs
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
let failed = 0;
const check = (cond, msg) => {
  if (!cond) {
    console.error(`FAIL  ${msg}`);
    failed += 1;
  } else {
    console.log(`ok    ${msg}`);
  }
};

const read = (rel) => fs.readFileSync(path.join(root, rel), "utf8");

const appDelegate = read("AppForCheckMoney/AppDelegate.swift");
const sceneDelegate = read("AppForCheckMoney/SceneDelegate.swift");
const info = read("AppForCheckMoney/Resources/Info.plist");
const cloud = read("AppForCheckMoney/Services/SharedBudgetCloudKit.swift");
const service = read("AppForCheckMoney/Services/SharedBudgetService.swift");
const spaces = read("AppForCheckMoney/Views/SpacesView.swift");
const sharing = read("AppForCheckMoney/Views/Components/CloudSharingController.swift");
const pbx = read("AppForCheckMoney.xcodeproj/project.pbxproj");

const features = read("Shared/ProductFeatures.swift");
const sharedBudgetOn = /static let sharedBudgetEnabled = true/.test(features);
check(
  sharedBudgetOn
    ? /CKSharingSupported<\/key>\s*<true\/>/.test(info)
    : /CKSharingSupported<\/key>\s*<false\/>/.test(info),
  sharedBudgetOn ? "CKSharingSupported = YES" : "CKSharingSupported = NO while shared budget is off"
);
check(info.includes("UIApplicationSceneManifest"), "scene manifest present");
check(info.includes("UISceneDelegateClassName"), "Info.plist names SceneDelegate");
check(info.includes("SceneDelegate"), "SceneDelegate class in Info.plist");

check(sceneDelegate.includes("UIWindowSceneDelegate"), "SceneDelegate is UIWindowSceneDelegate");
check(
  sceneDelegate.includes("windowScene(_:userDidAcceptCloudKitShareWith:") ||
    sceneDelegate.includes("userDidAcceptCloudKitShareWith"),
  "SceneDelegate handles userDidAcceptCloudKitShareWith"
);
check(
  sceneDelegate.includes("cloudKitShareMetadata"),
  "SceneDelegate handles cold-start connectionOptions metadata"
);
check(
  sceneDelegate.includes("SharedBudgetService.shared.acceptShare"),
  "SceneDelegate routes to SharedBudgetService.acceptShare"
);

check(
  appDelegate.includes("configurationForConnecting"),
  "AppDelegate returns scene configuration with SceneDelegate"
);
check(appDelegate.includes("SceneDelegate.self"), "configuration.delegateClass = SceneDelegate");
check(
  appDelegate.includes("userDidAcceptCloudKitShareWith"),
  "AppDelegate keep fallback accept handler"
);
check(
  appDelegate.includes("didReceiveRemoteNotification"),
  "AppDelegate refreshes share on CloudKit silent push"
);

check(cloud.includes("CKAcceptSharesOperation"), "accept uses CKAcceptSharesOperation");
check(
  cloud.includes("metadata.containerIdentifier"),
  "accept targets metadata.containerIdentifier"
);
check(cloud.includes("ensureSharedDatabaseSubscription"), "shared DB subscription helper");
check(cloud.includes("CKDatabaseSubscription"), "CKDatabaseSubscription on sharedCloudDatabase");
check(
  cloud.includes("CKSubscription.NotificationInfo"),
  "uses CKSubscription.NotificationInfo (Xcode 26)"
);
check(!cloud.includes("CKNotificationInfo()"), "no deprecated CKNotificationInfo()");
check(cloud.includes("sharedCloudDatabase"), "uses sharedCloudDatabase");
check(
  cloud.includes("CKFetchRecordZoneChangesOperation") || service.includes("fetchAllRecords"),
  "fetches shared zone changes after accept"
);

check(service.includes("acceptShare(metadata:"), "acceptShare API");
check(service.includes("source:"), "accept logs source");
check(service.includes("lastAcceptDiagnostic"), "accept diagnostic published");
check(service.includes("ensureSharedDatabaseSubscription"), "accept ensures shared subscription");
check(service.includes("hierarchicalRootRecordID"), "requires hierarchical rootRecord ID");
check(service.includes("share.error.acceptFailed"), "accept failure uses acceptFailed copy");
check(service.includes("role = .participant"), "sets participant role after accept");
check(service.includes("status = .active"), "sets active after successful accept");
check(service.includes("publicPermission = .none"), "share stays private (invite link)");
check(sharing.includes(".allowReadWrite"), "invite UI allows readWrite for participants");

check(spaces.includes("share.accept.inProgress"), "participant joining copy");
check(spaces.includes("lastAcceptDiagnostic"), "UI shows accept diagnostic on error");
check(spaces.includes("share.error"), "error accessibility id");

check(pbx.includes("SceneDelegate.swift in Sources"), "SceneDelegate in pbx Sources");
check(pbx.includes("SF00000000000000000006 /* SceneDelegate.swift */"), "SceneDelegate fileRef");
check(/CURRENT_PROJECT_VERSION = 218;/.test(pbx), "build number is 218");

for (const loc of ["en", "ru", "be"]) {
  const body = read(`AppForCheckMoney/Resources/${loc}.lproj/Localizable.strings`);
  for (const key of [
    "share.error.acceptFailed",
    "share.error.acceptMissingRoot",
    "share.accept.inProgress",
  ]) {
    check(body.includes(`"${key}"`), `${loc} has ${key}`);
  }
}

const ru = read("AppForCheckMoney/Resources/ru.lproj/Localizable.strings");
const shareLines = ru.match(/"share\.[^"]+" = "[^"]*"/g)?.join("\n") ?? "";
check(!/[ёЁ]/.test(shareLines), "ru share strings have no ё");
check(!/[—–]/.test(shareLines), "ru share strings have no long dashes");

if (failed) {
  console.error(`\ncloudkit-share-accept-selftest failed (${failed})`);
  process.exit(1);
}
console.log("\ncloudkit-share-accept-selftest passed");
