#!/usr/bin/env node
/**
 * Guards SpeechRecognizer AVAudioSession policy:
 * - prepare() / permission must not activate the session
 * - recording uses playAndRecord + duckOthers (not bare .record)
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
    "duckOthers = true",
    "notifyOthersOnDeactivation = true",
    "prepareMustNotActivate = true",
  ]) {
    if (!block.includes(needle)) fail(`AudioSessionPolicy missing ${needle}`);
    else ok(`policy: ${needle}`);
  }
}

if (/warmSessionIfNeeded|sessionWarm/.test(speech)) {
  fail("legacy session warm-up still present (stops background music on prepare)");
} else {
  ok("no session warm-up on prepare");
}

const prepareFn = speech.match(/func prepare\(\) async \{[\s\S]*?\n    \}/);
if (!prepareFn) {
  fail("prepare() not found");
} else {
  const body = prepareFn[0];
  // Comments may mention AVAudioSession; only real activation APIs are forbidden.
  // prepare() may call prewarmAudioPath() which configures category without setActive.
  if (/setActive\s*\(|activateSessionForSpeech\s*\(/.test(body)) {
    fail("prepare() must not activate AVAudioSession");
  } else {
    ok("prepare() does not activate AVAudioSession");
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
} else if (/setActive\s*\(/.test(prewarmFn[0])) {
  fail("prewarmAudioPath must not setActive (would duck/stop music early)");
} else {
  ok("prewarmAudioPath does not setActive");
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

if (!speech.includes("activateSessionForSpeech()")) {
  fail("activateSessionForSpeech() call site missing");
} else {
  ok("activateSessionForSpeech() exists");
}

if (!/setCategory\(\s*\n\s*\.playAndRecord/.test(speech) && !speech.includes(".playAndRecord")) {
  fail("playAndRecord category missing");
} else {
  ok("playAndRecord category used");
}

if (!speech.includes(".duckOthers")) {
  fail("duckOthers option missing");
} else {
  ok("duckOthers option present");
}

// Bare `.record` category interrupts other audio — refuse it for speech input.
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

// Finished / cancelled utterances must release the session.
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

const watchPath = path.join(root, "CheckMoneyWatch/WatchSpeechRecognizer.swift");
const watch = fs.readFileSync(watchPath, "utf8");
if (/AVAudioSession|setCategory|setActive/.test(watch)) {
  fail("WatchSpeechRecognizer must not touch AVAudioSession (system dictation only)");
} else {
  ok("watchOS uses system dictation without AVAudioSession");
}

// Repo-wide: only SpeechRecognizer should own the shared session.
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

if (failed) {
  console.error(`\n${failed} failure(s)`);
  process.exit(1);
}
console.log("\nAll audio-session self-tests passed.");
