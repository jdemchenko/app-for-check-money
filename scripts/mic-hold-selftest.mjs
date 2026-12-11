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
  check(touchEnded(s) === "finished", "release without swipe finishes");
  check(s.phase === "idle", "idle after release finish");
}

{
  const s = session();
  touchBegan(s);
  check(touchMoved(s, 0, -LOCK * 0.15) == null, "small up does not lock");
  check(lockProgress(s) < HINT_START, "hint still hidden below start fraction");
  check(touchMoved(s, 0, -LOCK * 0.55) == null, "mid lift still holding");
  check(lockProgress(s) >= HINT_START, "hint progress after partial lift");
  check(touchMoved(s, 0, -LOCK) === "locked", "threshold locks");
  check(s.phase === "locked", "phase locked");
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

if (failed) {
  console.error(`\nmic-hold-selftest: ${failed} failure(s)`);
  process.exit(1);
}
console.log("\nmic-hold-selftest: all passed");
