#!/usr/bin/env node
/**
 * Guards CKShare invite sheet + human error mapping for shared budget.
 * Run: node scripts/cloudkit-share-invite-selftest.mjs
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

const service = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/SharedBudgetService.swift"),
  "utf8"
);
const sharing = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/Components/CloudSharingController.swift"),
  "utf8"
);
const errorMap = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/SharedCloudKitError.swift"),
  "utf8"
);
const spaces = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/SpacesView.swift"),
  "utf8"
);
const pbx = fs.readFileSync(
  path.join(root, "AppForCheckMoney.xcodeproj/project.pbxproj"),
  "utf8"
);

check(errorMap.includes("enum SharedCloudKitError"), "SharedCloudKitError exists");
check(errorMap.includes("userMessage(for"), "maps CKError to user message");
check(errorMap.includes('Logger(subsystem: "com.jdemchenko.CheckMoney"'), "logs CKError.code");
check(errorMap.includes("share.error.schema"), "schema error key used");

check(service.includes("perRecordSaveBlock"), "save captures server CKShare for URL");
check(service.includes("ensureOwnerShareReady"), "ensureOwnerShareReady before sheet");
check(service.includes("cloudKitContainer"), "exposes same CKContainer to sheet");
check(service.includes("SharedCloudKitError.userMessage"), "service uses human mapper");
check(service.includes("sharingControllerDidFail"), "surfaces sheet save failures");
check(service.includes("publicPermission = .none"), "CKShare starts private");
check(
  service.includes("save(records: [root, share]") || service.includes("save(records: [root, share],"),
  "root+share saved together"
);

check(sharing.includes("UICloudSharingController(share: share, container: container)"), "uses saved-share initializer");
check(sharing.includes(".allowPrivate"), "availablePermissions allowPrivate");
check(sharing.includes(".allowPublic"), "availablePermissions allowPublic");
check(sharing.includes("failedToSaveShareWithError"), "handles failedToSaveShare");
check(sharing.includes("onFailed"), "onFailed callback wired");
check(sharing.includes("itemTitle(for"), "share title for sheet");

check(spaces.includes("GlassActionButton"), "invite uses GlassActionButton");
check(spaces.includes("share.action.shareAccess") || spaces.includes("share.action.invite"), "localized invite CTA");
check(spaces.includes("person.badge.plus") || spaces.includes("square.and.arrow.up"), "invite SF Symbol");
check(spaces.includes("share.action.retry"), "retry CTA on error");
check(spaces.includes("budgetFactsCard"), "Name/Role/Balance in glass card");
check(spaces.includes("shareService.cloudKitContainer"), "sheet uses service container");
check(spaces.includes("sharingControllerDidFail"), "SpacesView wires onFailed");

check(pbx.includes("SharedCloudKitError.swift in Sources"), "SharedCloudKitError in pbx Sources");
check(
  pbx.includes("SF00000000000000000005 /* SharedCloudKitError.swift */"),
  "SharedCloudKitError fileRef id does not collide with AppDelegate"
);
check(
  pbx.includes("SF00000000000000000015 /* SharedCloudKitError.swift in Sources */"),
  "SharedCloudKitError build file id does not collide with AppDelegate"
);
check(/CURRENT_PROJECT_VERSION = 185;/.test(pbx), "build number is 185");
check(service.includes("handleStaleShareZone"), "stale CMShare zone recovery");
check(errorMap.includes("isMissingZone"), "isMissingZone helper");
check(spaces.includes("share.action.recreate") || spaces.includes("share.disconnected.zoneGone"), "UI recreate path");
check(service.includes("handleStaleShareZone"), "stale CMShare zone recovery");
check(errorMap.includes("isMissingZone"), "isMissingZone helper");
check(spaces.includes("share.action.recreate") || spaces.includes("share.disconnected.zoneGone"), "UI recreate path");

const keys = [
  "share.action.invite",
  "share.action.shareAccess",
  "share.action.retry",
  "share.action.recreate",
  "share.status.error",
  "share.status.unavailableBudget",
  "share.disconnected.zoneGone",
  "share.error.generic",
  "share.error.network",
  "share.error.schema",
  "share.error.missingURL",
  "share.error.missingZone",
  "share.error.quota",
  "share.error.invite",
  "share.error.shareConflict",
];
for (const loc of ["en", "ru", "be"]) {
  const body = fs.readFileSync(
    path.join(root, `AppForCheckMoney/Resources/${loc}.lproj/Localizable.strings`),
    "utf8"
  );
  for (const key of keys) {
    check(body.includes(`"${key}"`), `${loc} has ${key}`);
  }
}

const ru = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Resources/ru.lproj/Localizable.strings"),
  "utf8"
);
check(ru.includes('"share.action.invite" = "Пригласить"'), "ru Invite CTA short");
check(ru.includes('"share.action.shareAccess" = "Поделиться доступом"'), "ru Share access CTA");
check(ru.includes('"share.status.error" = "Сбой синхронизации"'), "ru error title not bare Error");
check(!/[ёЁ]/.test(ru.match(/"share\.[^"]+" = "[^"]*"/g)?.join("\n") ?? ""), "ru share strings have no ё");

if (failed) {
  console.error(`\ncloudkit-share-invite-selftest failed (${failed})`);
  process.exit(1);
}
console.log("\ncloudkit-share-invite-selftest passed");

