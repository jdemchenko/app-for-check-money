#!/usr/bin/env node
/**
 * Locks the CloudKit / iCloud / App Group entitlements matrix across targets.
 * Family share (CKShare) uses the same iCloud container as private SwiftData sync.
 * Watch / widgets intentionally do NOT get CloudKit (WCSession / Keychain Sharing).
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const CONTAINER = "iCloud.com.jdemchenko.CheckMoney";
let failed = 0;

function assert(cond, msg) {
  if (!cond) {
    console.error("FAIL:", msg);
    failed += 1;
  } else {
    console.log("ok:", msg);
  }
}

function read(rel) {
  return fs.readFileSync(path.join(root, rel), "utf8");
}

/** Strip XML comments so doc notes like "no CloudKit" do not false-positive. */
function plistBody(xml) {
  return xml.replace(/<!--[\s\S]*?-->/g, "");
}

const appEnt = plistBody(read("AppForCheckMoney/AppForCheckMoney.entitlements"));
const watchEnt = plistBody(read("CheckMoneyWatch/CheckMoneyWatch.entitlements"));
const watchWidgetEnt = plistBody(
  read("CheckMoneyWatchWidgets/CheckMoneyWatchWidgets.entitlements")
);
const phoneWidgetEnt = plistBody(
  read("CheckMoneyPhoneWidgets/CheckMoneyPhoneWidgets.entitlements")
);
const info = read("AppForCheckMoney/Resources/Info.plist");
const dataStore = read("AppForCheckMoney/Services/DataStore.swift");
const appDelegate = read("AppForCheckMoney/AppDelegate.swift");
const pbx = read("AppForCheckMoney.xcodeproj/project.pbxproj");
const sharedDocs = read("docs/shared-budget-cloudkit.md");

// --- Main iPhone app: CloudKit + KVS + push + keychain ---
assert(appEnt.includes(CONTAINER), "app entitlements list CloudKit container");
assert(
  appEnt.includes("com.apple.developer.icloud-container-identifiers"),
  "app has icloud-container-identifiers"
);
assert(
  /com\.apple\.developer\.icloud-services[\s\S]*CloudKit/.test(appEnt),
  "app icloud-services includes CloudKit"
);
assert(appEnt.includes("aps-environment"), "app has aps-environment for remote-notification");
assert(
  appEnt.includes("com.apple.developer.ubiquity-kvstore-identifier"),
  "app has ubiquity-kvstore-identifier for settings mirror"
);
assert(
  appEnt.includes("keychain-access-groups"),
  "app has keychain-access-groups for widget snapshot"
);
assert(
  !appEnt.includes("com.apple.security.application-groups"),
  "app does not use App Groups (Keychain Sharing instead)"
);

// --- Watch / watch widgets: no CloudKit, no App Groups ---
for (const [label, body] of [
  ["watch", watchEnt],
  ["watch widgets", watchWidgetEnt],
]) {
  assert(!body.includes("icloud-container"), `${label}: no iCloud container entitlement`);
  assert(!body.includes("CloudKit"), `${label}: no CloudKit service`);
  assert(!body.includes("application-groups"), `${label}: no App Groups`);
}

// --- Phone widgets: keychain only (Live Activity / Control Center / home widgets) ---
assert(
  phoneWidgetEnt.includes("keychain-access-groups"),
  "phone widgets share keychain with app"
);
assert(
  !phoneWidgetEnt.includes("icloud-container"),
  "phone widgets: no CloudKit (snapshots via Keychain)"
);
assert(
  !phoneWidgetEnt.includes("application-groups"),
  "phone widgets: no App Groups"
);

// --- Info.plist share accept + push ---
// CKSharingSupported tracks ProductFeatures.sharedBudgetEnabled (false for 1.x).
const features = read("Shared/ProductFeatures.swift");
const sharedBudgetOn = /static let sharedBudgetEnabled = true/.test(features);
assert(
  sharedBudgetOn
    ? /<key>CKSharingSupported<\/key>\s*<true\/>/.test(info)
    : /<key>CKSharingSupported<\/key>\s*<false\/>/.test(info),
  sharedBudgetOn
    ? "CKSharingSupported = true"
    : "CKSharingSupported = false while shared budget is off"
);
assert(info.includes("remote-notification"), "UIBackgroundModes includes remote-notification");

// --- Code wiring ---
assert(
  dataStore.includes(`cloudKitContainerID = "${CONTAINER}"`),
  "DataStore.cloudKitContainerID matches entitlements"
);
assert(
  /cloudKitDatabase:\s*\.private\(cloudKitContainerID\)/.test(dataStore),
  "ModelConfiguration uses .private(container)"
);
assert(
  appDelegate.includes("userDidAcceptCloudKitShareWith"),
  "AppDelegate accepts CKShare invitations"
);
assert(
  appDelegate.includes("SharedBudgetService.shared.acceptShare"),
  "acceptShare routes to SharedBudgetService"
);
const sceneDelegate = read("AppForCheckMoney/SceneDelegate.swift");
assert(
  sceneDelegate.includes("userDidAcceptCloudKitShareWith"),
  "SceneDelegate accepts CKShare invitations (required with UIScene)"
);
assert(info.includes("UISceneDelegateClassName"), "Info.plist configures SceneDelegate");
assert(
  appDelegate.includes("configurationForConnecting"),
  "AppDelegate wires SceneDelegate via configurationForConnecting"
);

// --- pbxproj: entitlements files + SystemCapabilities only on iPhone ---
assert(
  pbx.includes("CODE_SIGN_ENTITLEMENTS = AppForCheckMoney/AppForCheckMoney.entitlements"),
  "pbx: app CODE_SIGN_ENTITLEMENTS"
);
assert(
  pbx.includes("CODE_SIGN_ENTITLEMENTS = CheckMoneyWatch/CheckMoneyWatch.entitlements"),
  "pbx: watch CODE_SIGN_ENTITLEMENTS"
);
assert(
  pbx.includes(
    "CODE_SIGN_ENTITLEMENTS = CheckMoneyWatchWidgets/CheckMoneyWatchWidgets.entitlements"
  ),
  "pbx: watch widgets CODE_SIGN_ENTITLEMENTS"
);
assert(
  pbx.includes(
    "CODE_SIGN_ENTITLEMENTS = CheckMoneyPhoneWidgets/CheckMoneyPhoneWidgets.entitlements"
  ),
  "pbx: phone widgets CODE_SIGN_ENTITLEMENTS"
);
assert(
  /SystemCapabilities = \{[\s\S]*com\.apple\.iCloud = \{[\s\S]*enabled = 1/.test(pbx),
  "pbx: iCloud SystemCapability enabled on iPhone target"
);

const versions = [...pbx.matchAll(/CURRENT_PROJECT_VERSION = (\d+);/g)].map((m) => m[1]);
assert(versions.length >= 8, "pbx has CURRENT_PROJECT_VERSION on all configs");
assert(
  versions.every((v) => v === versions[0]),
  `all targets share one build number (got ${[...new Set(versions)].join(",")})`
);
assert(Number(versions[0]) >= 182, `build number >= 182 (got ${versions[0]})`);

// --- Docs list shared record types for Production deploy ---
for (const type of ["CMSharedBudget", "CMSharedTxn", "CMSharedGoal", "CMSharedAccount"]) {
  assert(sharedDocs.includes(type), `docs mention ${type} for schema deploy`);
}
assert(sharedDocs.includes(CONTAINER), "docs name the single iCloud container");
assert(
  sharedDocs.includes("не нужен CloudKit") || sharedDocs.includes("without CloudKit"),
  "docs say watch/widgets stay without CloudKit"
);

if (failed) {
  console.error(`cloudkit-entitlements-selftest failed (${failed})`);
  process.exit(1);
}
console.log("cloudkit-entitlements-selftest passed");
