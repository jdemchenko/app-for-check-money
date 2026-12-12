#!/usr/bin/env node
/**
 * Guards SpeechRecognizer AVAudioSession policy:
 * - prepare() / prewarmAudioPath() must NOT setActive or setCategory (music must keep playing)
 * - recording uses playAndRecord; prefer mixWithOthers, duckOthers as fallback
 * - end of recording notifies others so background music can resume
 * - watchOS dictation path must not touch AVAudioSession
 *
 * Keep markers in sync with AppForCheckMoney/Services/SpeechRecognizer.swift
 * and CheckMoneyWatch/WatchSpeechRecognizer.swift.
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

const speechPath = path.join(root, "AppForCheckMoney/Services/SpeechRecognizer.swift");
const speech = fs.readFileSync(speechPath, "utf8");

const policyBlock = speech.match(/enum AudioSessionPolicy \{[\s\S]*?\n    \}/);
if (!policyBlock) {
  fail("AudioSessionPolicy enum missing");
} else {
  ok("AudioSessionPolicy present");
  const block = policyBlock[0];
  for (const needle of [
    "activateOnlyOnRecordingStart = true",
    'category = "playAndRecord"',
    "preferMixWithOthersOnStart = true",
    "duckOthers = true",
    "notifyOthersOnDeactivation = true",
    "prepareMustNotActivate = true",
    "prewarmMustNotTouchSession = true",
  ]) {
    if (!block.includes(needle)) fail(`AudioSessionPolicy missing ${needle}`);
    else ok(`policy: ${needle}`);
  }
}

if (/warmSessionIfNeeded|sessionWarm/.test(speech)) {
  fail("legacy session warm-up still present (stops background music on prepare)");
} else {
  ok("no legacy sessionWarm activator");
}

const prepareFn = speech.match(/func prepare\(\) async \{[\s\S]*?\n    \}/);
if (!prepareFn) {
  fail("prepare() not found");
} else {
  const body = prepareFn[0];
  if (/setActive\s*\(|setCategory\s*\(|activateSessionForSpeech\s*\(/.test(body)) {
    fail("prepare() must not activate or configure AVAudioSession");
  } else {
    ok("prepare() does not touch AVAudioSession APIs");
  }
}

if (!speech.includes("func prewarmAudioPath()")) {
  fail("prewarmAudioPath() missing");
} else {
  ok("prewarmAudioPath() present");
}

const prewarmFn = speech.match(/func prewarmAudioPath\(\) \{[\s\S]*?\n    \}/);
if (!prewarmFn) {
  fail("prewarmAudioPath body missing");
} else {
  const body = prewarmFn[0];
  if (/setActive\s*\(|setCategory\s*\(|AVAudioSession|AVAudioEngine|activateSession/.test(body)) {
    fail("prewarmAudioPath must not touch AVAudioSession or create/start AVAudioEngine");
  } else {
    ok("prewarmAudioPath does not touch session or engine");
  }
}

if (/configureSessionCategoryIfNeeded/.test(speech)) {
  fail("configureSessionCategoryIfNeeded must not exist (category only at recording start)");
} else {
  ok("no category-only prewarm helper");
}

// setActive(true) only inside activateSessionForSpeech
const setActiveTrues = [...speech.matchAll(/setActive\(\s*true/g)];
if (setActiveTrues.length === 0) {
  fail("setActive(true) missing from recording start");
} else {
  ok(`setActive(true) sites: ${setActiveTrues.length}`);
}

const activateFn = speech.match(/private func activateSessionForSpeech\(\) throws \{[\s\S]*?\n    \}/);
if (!activateFn) {
  fail("activateSessionForSpeech() missing");
} else {
  ok("activateSessionForSpeech() exists");
  if (!activateFn[0].includes(".mixWithOthers")) {
    fail("activateSessionForSpeech should prefer mixWithOthers");
  } else {
    ok("activateSessionForSpeech prefers mixWithOthers");
  }
  if (!activateFn[0].includes(".duckOthers")) {
    fail("activateSessionForSpeech should keep duckOthers fallback");
  } else {
    ok("activateSessionForSpeech has duckOthers fallback");
  }
}

// Ensure no setActive(true) outside activateSessionForSpeech
const withoutActivate = speech.replace(
  /private func activateSessionForSpeech\(\) throws \{[\s\S]*?\n    \}/,
  "private func activateSessionForSpeech() throws { /* stripped */ }"
);
if (/setActive\(\s*true/.test(withoutActivate)) {
  fail("setActive(true) found outside activateSessionForSpeech");
} else {
  ok("setActive(true) only inside activateSessionForSpeech");
}

if (!speech.includes(".playAndRecord")) {
  fail("playAndRecord category missing");
} else {
  ok("playAndRecord category used");
}

if (!speech.includes(".duckOthers")) {
  fail("duckOthers option missing");
} else {
  ok("duckOthers option present");
}

if (/setCategory\(\s*\.record\b/.test(speech) || /setCategory\(\s*\n\s*\.record\b/.test(speech)) {
  fail("bare .record category still used (interrupts background music)");
} else {
  ok("no bare .record category");
}

if (!speech.includes("deactivateSessionNotifyingOthers")) {
  fail("deactivateSessionNotifyingOthers helper missing");
} else {
  ok("deactivate helper present");
}

if (!speech.includes(".notifyOthersOnDeactivation")) {
  fail("notifyOthersOnDeactivation missing");
} else {
  ok("notifyOthersOnDeactivation present");
}

const emit = speech.match(/private func emitFinishedAndCleanup\(\) \{[\s\S]*?\n    \}/);
if (!emit) {
  fail("emitFinishedAndCleanup missing");
} else if (!/teardownEngine\(deactivateSession:\s*true/.test(emit[0])) {
  fail("emitFinishedAndCleanup must deactivate session");
} else {
  ok("emitFinishedAndCleanup deactivates session");
}

const cancel = speech.match(/func cancel\(\) \{[\s\S]*?\n    \}/);
if (!cancel) {
  fail("cancel() missing");
} else if (!cancel[0].includes("teardownEngine(deactivateSession: true)")) {
  fail("cancel() must deactivate session");
} else {
  ok("cancel() deactivates session");
}

if (!speech.includes("wantsListening")) {
  fail("wantsListening gate missing (quick release race)");
} else {
  ok("wantsListening gate present");
}

if (!speech.includes("keepEngineShell")) {
  fail("keepEngineShell reuse missing");
} else {
  ok("engine shell reuse present");
}

const watchPath = path.join(root, "CheckMoneyWatch/WatchSpeechRecognizer.swift");
const watch = fs.readFileSync(watchPath, "utf8");
if (/AVAudioSession|setCategory|setActive/.test(watch)) {
  fail("WatchSpeechRecognizer must not touch AVAudioSession (system dictation only)");
} else {
  ok("watchOS uses system dictation without AVAudioSession");
}

function walk(dir, out = []) {
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    if (ent.name === ".git" || ent.name === "build" || ent.name === "node_modules") continue;
    const p = path.join(dir, ent.name);
    if (ent.isDirectory()) walk(p, out);
    else if (ent.name.endsWith(".swift")) out.push(p);
  }
  return out;
}

const offenders = [];
for (const file of walk(root)) {
  if (file.endsWith("SpeechRecognizer.swift")) continue;
  const text = fs.readFileSync(file, "utf8");
  if (/AVAudioSession\.sharedInstance\(\)\s*\.(setCategory|setActive)/.test(text)) {
    offenders.push(path.relative(root, file));
  }
}
if (offenders.length) {
  fail(`unexpected AVAudioSession activate outside SpeechRecognizer: ${offenders.join(", ")}`);
} else {
  ok("no other Swift file activates AVAudioSession");
}

// Home / Add must still call prewarm after prepare (recognizers only).
const home = fs.readFileSync(path.join(root, "AppForCheckMoney/Views/HomeView.swift"), "utf8");
const add = fs.readFileSync(path.join(root, "AppForCheckMoney/Views/AddTransactionView.swift"), "utf8");
if (!home.includes("prewarmAudioPath()")) fail("HomeView should call prewarmAudioPath");
else ok("HomeView calls prewarmAudioPath");
if (!add.includes("prewarmAudioPath()")) fail("AddTransactionView should call prewarmAudioPath");
else ok("AddTransactionView calls prewarmAudioPath");

if (failed) {
  console.error(`\n${failed} failure(s)`);
  process.exit(1);
}
console.log("\nAll audio-session self-tests passed.");
