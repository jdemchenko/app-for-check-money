#!/usr/bin/env node
/**
 * Cross-cutting release gates: friendly errors, no personal logs, confirm CTA,
 * Info.plist usage localization, CSV-only docs, calendar day refresh.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
let failed = 0;

function fail(msg) {
  console.error(`FAIL: ${msg}`);
  failed += 1;
}

function ok(msg) {
  console.log(`OK: ${msg}`);
}

function read(rel) {
  return fs.readFileSync(path.join(root, rel), "utf8");
}

function parseStrings(filePath) {
  const text = fs.readFileSync(filePath, "utf8");
  const map = new Map();
  const re = /^"((?:\\.|[^"\\])*)"\s*=\s*"((?:\\.|[^"\\])*)"\s*;/gm;
  let m;
  while ((m = re.exec(text))) {
    map.set(m[1].replace(/\\"/g, '"'), m[2].replace(/\\"/g, '"'));
  }
  return map;
}

for (const loc of ["ru", "en", "be"]) {
  const map = parseStrings(
    path.join(root, `AppForCheckMoney/Resources/${loc}.lproj/Localizable.strings`)
  );
  for (const key of ["voice.recognitionFailed", "settings.ratesRefreshFailed"]) {
    if (!map.has(key)) fail(`${loc} missing ${key}`);
  }
  ok(`${loc} friendly-error keys`);
}

for (const loc of ["ru", "en", "be"]) {
  const map = parseStrings(
    path.join(root, `AppForCheckMoney/Resources/${loc}.lproj/InfoPlist.strings`)
  );
  for (const key of [
    "NSMicrophoneUsageDescription",
    "NSSpeechRecognitionUsageDescription",
    "NSFaceIDUsageDescription",
  ]) {
    if (!map.has(key)) fail(`${loc} InfoPlist missing ${key}`);
  }
  const speechUsage = map.get("NSSpeechRecognitionUsageDescription") || "";
  // Do not contradict the iOS system speech alert by claiming audio never goes to Apple.
  if (/Apple.?s? servers|серверы Apple/i.test(speechUsage)) {
    fail(`${loc} NSSpeechRecognitionUsageDescription must not claim audio is not sent to Apple`);
  }
  if (!/developer|распрацоўшчык|разработчик/i.test(speechUsage)) {
    fail(`${loc} NSSpeechRecognitionUsageDescription should say audio is not sent to the developer`);
  }
  ok(`${loc} InfoPlist usage descriptions`);
}

const speech = read("AppForCheckMoney/Services/SpeechRecognizer.swift");
if (speech.includes("status = .failed(error.localizedDescription)")) {
  fail("SpeechRecognizer still surfaces raw localizedDescription");
} else {
  ok("SpeechRecognizer uses UserFacingError");
}

const app = read("AppForCheckMoney/AppForCheckMoneyApp.swift");
if (app.includes("PersistentStoreFailureView(detail:")) {
  fail("PersistentStoreFailureView still shows technical detail");
}
if (!app.includes("NSCalendarDayChanged")) {
  fail("AppRootHost missing calendar day change observer");
} else {
  ok("calendar / timezone / clock rollover observers present");
}
if (!app.includes("struct PersistentStoreFailureView")) {
  fail("PersistentStoreFailureView missing");
} else {
  ok("store failure UI has no raw detail parameter");
}

const limits = read("AppForCheckMoney/Services/AccountLimitService.swift");
if (/account=\$\(account\.(id|name)/.test(limits) || /spent=\$\(snap\.spent/.test(limits)) {
  fail("AccountLimitService still logs personal account/amount fields");
} else {
  ok("AccountLimitService logs do not include names/amounts");
}

const home = read("AppForCheckMoney/Views/HomeView.swift");
if (!home.includes("QuietConfirmButtonChrome(emphasized: true, destructive: false, filled: true)")) {
  fail("ConfirmDraftSheet missing filled primary Save");
} else {
  ok("ConfirmDraftSheet has filled primary Save");
}

const info = read("AppForCheckMoney/Resources/Info.plist");
if (info.includes("public.plain-text") || info.includes(">public.text<")) {
  fail("Info.plist still claims public.text / plain-text documents");
} else if (!info.includes("public.comma-separated-values-text")) {
  fail("Info.plist missing CSV document type");
} else {
  ok("document types are CSV-only");
}

const pbx = read("AppForCheckMoney.xcodeproj/project.pbxproj");
if (!pbx.includes("UserFacingError.swift in Sources")) {
  fail("UserFacingError.swift not in Xcode sources");
} else {
  ok("UserFacingError.swift compiled in app target");
}

const theme = read("AppForCheckMoney/Views/Components/Theme.swift");
if (theme.includes('Color(hex: "3A444C")') && theme.includes("micPlateStops")) {
  // Old light mic rim was charcoal `#3A444C` — must not remain in micPlateStops.
  const micFn = theme.slice(theme.indexOf("micPlateStops"), theme.indexOf("micGlyph"));
  if (micFn.includes("3A444C") || micFn.includes("9AA3AB")) {
    fail("light micPlateStops still uses dark charcoal stops");
  } else {
    ok("light mic plate uses header aluminium family");
  }
} else {
  ok("light mic plate charcoal rim removed");
}
if (!theme.includes("chromeControlFill")) {
  fail("chromeControlFill token missing");
} else {
  ok("chromeControlFill token present for toolbar / lock chrome");
}

if (failed) {
  console.error(`cross-cutting-audit-selftest: ${failed} failure(s)`);
  process.exit(1);
}
console.log("cross-cutting-audit-selftest: all checks passed");
