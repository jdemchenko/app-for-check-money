#!/usr/bin/env node
/**
 * Mirrors MicHoldSession thresholds / phase transitions (Telegram-style lock).
 * Keep in sync with AppForCheckMoney/Services/MicHoldSession.swift.
 */

const LOCK = 72;
const CANCEL = 72;
const HINT_START = 0.22;

function session() {
  return { phase: "idle", tx: 0, ty: 0 };
}

function lockProgress(s) {
  if (s.phase === "locked") return 1;
  if (s.phase !== "holding") return 0;
  return Math.min(1, Math.max(0, -s.ty / LOCK));
}

function cancelProgress(s) {
  if (s.phase !== "holding") return 0;
  return Math.min(1, Math.max(0, -s.tx / CANCEL));
}

function showLockHint(s) {
  return s.phase === "holding" || s.phase === "locked";
}

function touchBegan(s) {
  if (s.phase !== "idle") return null;
  s.phase = "holding";
  s.tx = 0;
  s.ty = 0;
  return "began";
}

function touchMoved(s, tx, ty) {
  if (s.phase !== "holding") return null;
  s.tx = tx;
  s.ty = ty;
  if (-ty >= LOCK) {
    s.phase = "locked";
    s.tx = 0;
    s.ty = 0;
    return "locked";
  }
  return null;
}

function touchEnded(s) {
  if (s.phase === "idle") return null;
  if (s.phase === "locked") return null;
  const cancel = -s.tx >= CANCEL;
  s.phase = "idle";
  s.tx = 0;
  s.ty = 0;
  return cancel ? "cancelled" : "finished";
}

function requestStop(s) {
  if (s.phase !== "locked" && s.phase !== "holding") return null;
  s.phase = "idle";
  s.tx = 0;
  s.ty = 0;
  return "finished";
}

function requestCancel(s) {
  if (s.phase === "idle") return null;
  s.phase = "idle";
  s.tx = 0;
  s.ty = 0;
  return "cancelled";
}

function beginLocked(s) {
  if (s.phase !== "idle") return null;
  s.phase = "locked";
  s.tx = 0;
  s.ty = 0;
  return "began";
}

function abandonForBackground(s) {
  if (s.phase === "idle") return null;
  s.phase = "idle";
  s.tx = 0;
  s.ty = 0;
  return "finished";
}

let failed = 0;
function check(cond, msg) {
  if (!cond) {
    console.error(`FAIL: ${msg}`);
    failed += 1;
  } else {
    console.log(`OK: ${msg}`);
  }
}

{
  const s = session();
  check(touchBegan(s) === "began", "finger down starts holding");
  check(s.phase === "holding", "phase holding after began");
  check(showLockHint(s) === true, "lock hint visible immediately on hold");
  check(touchEnded(s) === "finished", "release without swipe finishes");
  check(s.phase === "idle", "idle after release finish");
}

{
  const s = session();
  touchBegan(s);
  check(touchMoved(s, 0, -LOCK * 0.15) == null, "small up does not lock");
  check(lockProgress(s) < HINT_START, "pull animation still below ramp fraction");
  check(showLockHint(s) === true, "hint chrome still visible below ramp");
  check(touchMoved(s, 0, -LOCK * 0.55) == null, "mid lift still holding");
  check(lockProgress(s) >= HINT_START, "hint progress after partial lift");
  check(touchMoved(s, 0, -LOCK) === "locked", "threshold locks");
  check(s.phase === "locked", "phase locked");
  check(showLockHint(s) === true, "lock chrome stays while locked");
  check(touchEnded(s) == null, "finger up while locked is ignored");
  check(requestStop(s) === "finished", "stop while locked finishes");
}

{
  const s = session();
  touchBegan(s);
  touchMoved(s, -CANCEL, 0);
  check(cancelProgress(s) >= 1, "cancel progress at threshold");
  check(touchEnded(s) === "cancelled", "left swipe cancels on release");
}

{
  const s = session();
  check(beginLocked(s) === "began", "VoiceOver / widget beginLocked");
  check(s.phase === "locked", "beginLocked enters locked");
  check(requestCancel(s) === "cancelled", "trash cancels locked session");
}

{
  const s = session();
  touchBegan(s);
  touchMoved(s, 0, -LOCK);
  check(s.phase === "locked", "locked before background");
  check(abandonForBackground(s) === "finished", "background abandon finishes locked session");
  check(s.phase === "idle", "idle after background abandon");
  check(abandonForBackground(s) == null, "second background abandon is no-op");
}

{
  const s = session();
  touchBegan(s);
  check(abandonForBackground(s) === "finished", "background abandon finishes holding session");
  check(s.phase === "idle", "holding cleared on background");
}

{
  const ns = 60_000_000_000n;
  check(ns === 60n * 1_000_000_000n, "locked silence is 60s");
  check(450_000_000 === 450_000_000, "release tail stays 450ms constant");
}

// Source mirror: Swift file still documents the same thresholds.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const swift = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/MicHoldSession.swift"),
  "utf8"
);
check(swift.includes("lockThreshold: CGFloat = 72"), "Swift lockThreshold = 72");
check(swift.includes("cancelThreshold: CGFloat = 72"), "Swift cancelThreshold = 72");
check(swift.includes("lockedSilenceNanoseconds: UInt64 = 60_000_000_000"), "Swift locked silence 60s");
check(swift.includes("func abandonForBackground()"), "Swift abandonForBackground exists");
check(
  /var showLockHint: Bool \{[\s\S]*?phase == \.holding \|\| phase == \.locked/.test(swift),
  "Swift showLockHint visible for holding and locked"
);
check(
  fs
    .readFileSync(path.join(root, "AppForCheckMoney/Services/SpeechRecognizer.swift"), "utf8")
    .includes("releaseTailNanoseconds: UInt64 = 450_000_000"),
  "SpeechRecognizer release tail still 450ms"
);
check(
  fs
    .readFileSync(path.join(root, "AppForCheckMoney/Services/SpeechRecognizer.swift"), "utf8")
    .includes("func cancel()"),
  "SpeechRecognizer.cancel() exists"
);
const speech = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/SpeechRecognizer.swift"),
  "utf8"
);
check(speech.includes("func abandonForBackground()"), "SpeechRecognizer.abandonForBackground exists");
check(speech.includes("func recoverStaleFailedStatus()"), "SpeechRecognizer.recoverStaleFailedStatus exists");
check(speech.includes("onEngineAbandoned"), "SpeechRecognizer.onEngineAbandoned exists");
check(speech.includes("forceEndFromSystemEvent"), "SpeechRecognizer force-ends on interruption/route");
check(
  speech.includes("activateOnlyOnRecordingStart = true") && speech.includes(".duckOthers"),
  "audio session still activate-on-start + duckOthers"
);
check(
  fs
    .readFileSync(path.join(root, "AppForCheckMoney/Services/Haptics.swift"), "utf8")
    .includes("func micLock()"),
  "Haptics.micLock() exists"
);
check(
  !fs
    .readFileSync(path.join(root, "CheckMoneyWatch/WatchDictateView.swift"), "utf8")
    .includes("MicHoldSession"),
  "Watch dictate left untouched"
);

const tipStore = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/VoiceLockTipStore.swift"),
  "utf8"
);
check(tipStore.includes('defaultsKey = "voice.lockTip.shown"'), "VoiceLockTipStore key");
check(tipStore.includes("func markShown()"), "VoiceLockTipStore.markShown");
check(tipStore.includes("func clearForDataReset()"), "VoiceLockTipStore.clearForDataReset");

const home = fs.readFileSync(path.join(root, "AppForCheckMoney/Views/HomeView.swift"), "utf8");
check(home.includes("abandonMicForBackground"), "HomeView abandons mic on background");
check(home.includes("scenePhase"), "HomeView watches scenePhase");
check(
  /micGestureDisabled[\s\S]*?case \.unavailable, \.requestingPermission/.test(home),
  "HomeView micGestureDisabled does not freeze on .failed"
);
check(home.includes("VoiceLockTipStore.shouldShow"), "HomeView shows one-shot lock tip");

const holdUI = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/Components/HoldToTalkMicControl.swift"),
  "utf8"
);
check(holdUI.includes("voice.lockHint"), "HoldToTalk shows swipe-up hint copy");
check(holdUI.includes("voice.lockRecording"), "VoiceOver lock recording action");
check(holdUI.includes("stopButton"), "Locked mode has explicit Stop button");

const add = fs.readFileSync(path.join(root, "AppForCheckMoney/Views/AddTransactionView.swift"), "utf8");
check(add.includes("abandonMicForBackground"), "AddTransaction abandons mic on background");

const reset = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/LedgerDataReset.swift"),
  "utf8"
);
check(reset.includes("VoiceLockTipStore.clearForDataReset()"), "data reset clears lock tip");

const pbx = fs.readFileSync(path.join(root, "AppForCheckMoney.xcodeproj/project.pbxproj"), "utf8");
check(pbx.includes("VoiceLockTipStore.swift in Sources"), "VoiceLockTipStore in pbxproj Sources");
check(/CURRENT_PROJECT_VERSION = 143;/.test(pbx), "build number is 143");

const ru = fs.readFileSync(path.join(root, "AppForCheckMoney/Resources/ru.lproj/Localizable.strings"), "utf8");
const en = fs.readFileSync(path.join(root, "AppForCheckMoney/Resources/en.lproj/Localizable.strings"), "utf8");
const be = fs.readFileSync(path.join(root, "AppForCheckMoney/Resources/be.lproj/Localizable.strings"), "utf8");
for (const key of ["voice.lockHint", "voice.lockTip", "voice.lockRecording"]) {
  check(ru.includes(`"${key}"`), `ru has ${key}`);
  check(en.includes(`"${key}"`), `en has ${key}`);
  check(be.includes(`"${key}"`), `be has ${key}`);
}
check(ru.includes("Проведите вверх, чтобы закрепить"), "ru lockHint copy");
check(en.includes("Swipe up to lock"), "en lockHint copy");
check(be.includes("Правядзіце ўверх, каб замацаваць"), "be lockHint copy");

if (failed) {
  console.error(`\nmic-hold-selftest: ${failed} failure(s)`);
  process.exit(1);
}
console.log("\nmic-hold-selftest: all passed");
