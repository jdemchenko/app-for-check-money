#!/usr/bin/env node
/**
 * Guards CKShare invite sheet + status machine + human error mapping for shared budget.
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
const cloud = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/SharedBudgetCloudKit.swift"),
  "utf8"
);
const models = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/SharedBudgetModels.swift"),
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
const quiet = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/Components/QuietConfirmPanel.swift"),
  "utf8"
);
const pbx = fs.readFileSync(
  path.join(root, "AppForCheckMoney.xcodeproj/project.pbxproj"),
  "utf8"
);

check(errorMap.includes("enum SharedCloudKitError"), "SharedCloudKitError exists");
check(errorMap.includes("userMessage(for"), "maps CKError to user message");
check(errorMap.includes("isMissingZone"), "detects missing CMShare zone");
check(errorMap.includes('Logger(subsystem: "com.jdemchenko.CheckMoney"'), "logs CKError.code");
check(errorMap.includes("share.error.schema"), "schema error key used");

check(cloud.includes("actor SharedBudgetCloudKit"), "CloudKit I/O runs in actor");
check(service.includes("SharedBudgetCloudKit"), "service uses CloudKit actor");
check(service.includes("ensureOwnerShareReady"), "ensureOwnerShareReady before sheet");
check(service.includes("cloudKitContainer"), "exposes same CKContainer to sheet");
check(service.includes("SharedCloudKitError.userMessage"), "service uses human mapper");
check(service.includes("sharingControllerDidFail"), "surfaces sheet save failures");
check(service.includes("publicPermission = .none"), "CKShare starts private");
check(service.includes("handleStaleShareZone"), "stale CMShare zone recovery");
check(service.includes("snap.status = .ready"), "createBudget sets ready, not inviting");
check(service.includes("SharedBudgetStatusResolver.ownerStatus"), "status from real CKShare");
check(service.includes("CloudSharingPresenter.present"), "presents without SwiftUI sheet host");
check(service.includes("await Task.yield()"), "yields so spinner can paint");
check(
  service.includes("save(records: [root, share]") || service.includes("save(records: [root, share],"),
  "root+share saved together"
);

check(models.includes("case ready"), "ready status in state machine");
check(models.includes("SharedBudgetStatusResolver"), "status resolver exists");
check(models.includes("SharedBudgetParticipantInfo"), "participant snapshot model");

check(sharing.includes("UICloudSharingController(share: share, container: container)"), "uses saved-share initializer");
check(sharing.includes("enum CloudSharingPresenter"), "UIKit presenter (no blank sheet)");
check(sharing.includes(".allowPrivate"), "availablePermissions allowPrivate");
check(sharing.includes(".allowPublic"), "availablePermissions allowPublic");
check(sharing.includes("failedToSaveShareWithError"), "handles failedToSaveShare");
check(sharing.includes("itemTitle(for"), "share title for sheet");
check(sharing.includes("itemThumbnailData(for"), "share thumbnail for sheet");
check(!sharing.includes("struct CloudSharingView"), "removed SwiftUI sheet host wrapper");

check(spaces.includes("AppConfirmationDialog"), "uses AppConfirmationDialog for stop/clear");
check(spaces.includes("common.disconnect"), "short Disconnect verb");
check(spaces.includes("ProgressView"), "loading spinner on create/invite");
check(spaces.includes("share.action.shareAccess") || spaces.includes("share.action.invite"), "localized invite CTA");
check(spaces.includes("person.badge.plus") || spaces.includes("square.and.arrow.up"), "invite SF Symbol");
check(spaces.includes("share.action.retry"), "retry CTA on error");
check(spaces.includes("budgetFactsCard"), "Name/Role/Balance in glass card");
check(spaces.includes("participantsSection"), "shows participants while waiting");
check(spaces.includes("share.status.ready"), "ready status copy wired");
check(!spaces.includes(".sheet(isPresented: $shareService.showSharingSheet)"), "no nested share sheet");
check(quiet.includes("typealias AppConfirmationDialog"), "AppConfirmationDialog alias");

check(pbx.includes("SharedCloudKitError.swift in Sources"), "SharedCloudKitError in pbx Sources");
check(pbx.includes("SharedBudgetCloudKit.swift in Sources"), "SharedBudgetCloudKit in pbx Sources");
check(
  pbx.includes("SF00000000000000000005 /* SharedCloudKitError.swift */"),
  "SharedCloudKitError fileRef id does not collide with AppDelegate"
);
check(
  pbx.includes("SF00000000000000000015 /* SharedCloudKitError.swift in Sources */"),
  "SharedCloudKitError build file id does not collide with AppDelegate"
);
check(/CURRENT_PROJECT_VERSION = 218;/.test(pbx), "build number is 218");
check(service.includes("handleStaleShareZone"), "stale CMShare zone recovery");
check(errorMap.includes("isMissingZone"), "isMissingZone helper");
check(spaces.includes("share.action.recreate") || spaces.includes("share.disconnected.zoneGone"), "UI recreate path");

const keys = [
  "share.action.invite",
  "share.action.shareAccess",
  "share.action.retry",
  "share.action.recreate",
  "share.status.ready",
  "share.status.ready.detail",
  "share.status.inviting",
  "share.status.error",
  "share.status.disconnected",
  "share.status.unavailableBudget",
  "share.participant.section",
  "share.participant.pending",
  "share.participant.accepted",
  "share.error.generic",
  "share.error.network",
  "share.error.schema",
  "share.error.missingURL",
  "share.error.quota",
  "share.error.invite",
  "share.error.shareConflict",
  "common.disconnect",
  "common.leave",
  "common.clear",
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
check(ru.includes('"share.status.ready" = "Общий бюджет создан"'), "ru ready title");
check(ru.includes('"share.status.inviting" = "Приглашение отправлено"'), "ru inviting title kept for real invites");
check(ru.includes('"share.status.disconnected" = "Отключен"'), "ru disconnected not rejected");
check(ru.includes('"common.disconnect" = "Отключить"'), "ru short disconnect verb");
check(ru.includes('"share.status.error" = "Сбой синхронизации"'), "ru error title not bare Error");
const shareLines = ru.match(/"share\.[^"]+" = "[^"]*"/g)?.join("\n") ?? "";
check(!/[ёЁ]/.test(shareLines), "ru share strings have no ё");
check(!/[—–]/.test(shareLines), "ru share strings have no long dashes");

// Status machine pure checks (mirror SharedBudgetStatusResolver).
function ownerStatus({ accepted, pending, inviteOffered }) {
  if (accepted) return "active";
  if (pending || inviteOffered) return "inviting";
  return "ready";
}
check(ownerStatus({ accepted: false, pending: false, inviteOffered: false }) === "ready", "no invitees => ready");
check(ownerStatus({ accepted: false, pending: true, inviteOffered: false }) === "inviting", "pending => inviting");
check(ownerStatus({ accepted: true, pending: false, inviteOffered: false }) === "active", "accepted => active");
check(ownerStatus({ accepted: false, pending: false, inviteOffered: true }) === "inviting", "offered flag => inviting");

if (failed) {
  console.error(`\ncloudkit-share-invite-selftest failed (${failed})`);
  process.exit(1);
}
console.log("\ncloudkit-share-invite-selftest passed");
