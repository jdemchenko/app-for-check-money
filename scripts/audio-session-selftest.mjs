#!/usr/bin/env node
/**
 * Guards SpeechRecognizer AVAudioSession policy:
 * - Light prewarm when foreign audio plays: no setActive / setCategory
 * - Full prewarm when silent: may activate early for fast mic start
 * - Recording uses playAndRecord; prefer mixWithOthers, duckOthers as fallback
 * - End of recording notifies others so background music can resume
 * - Foreground rechecks prewarm branch; background releases idle full prewarm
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
    'category = "playAndRecord"',
    "preferMixWithOthersOnStart = true",
    "duckOthers = true",
    "notifyOthersOnDeactivation = true",
    "prepareMustNotActivate = true",
    "lightPrewarmWhenOtherAudioPlaying = true",
    "lightPrewarmMustNotTouchSession = true",
    "fullPrewarmWhenSilent = true",
    "fullPrewarmMayActivateSession = true",
    "recheckPrewarmOnForeground = true",
    "releaseIdlePrewarmOnBackground = true",
    "sessionActivationOffMainThread = true",
    "guardEngineIOBeforePrepare = true",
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
  if (/setActive\s*\(|setCategory\s*\(/.test(body)) {
    fail("prepare() must not call setActive/setCategory directly");
  } else {
    ok("prepare() does not call setActive/setCategory directly");
  }
}

if (!speech.includes("func prewarmAudioPath()")) {
  fail("prewarmAudioPath() missing");
} else {
  ok("prewarmAudioPath() present");
}

if (!speech.includes("isOtherAudioPlaying")) {
  fail("must read AVAudioSession.isOtherAudioPlaying");
} else {
  ok("reads isOtherAudioPlaying");
}

if (!speech.includes("secondaryAudioShouldBeSilencedHint")) {
  fail("must read secondaryAudioShouldBeSilencedHint");
} else {
  ok("reads secondaryAudioShouldBeSilencedHint");
}

if (!speech.includes("static func isForeignAudioPlaying")) {
  fail("isForeignAudioPlaying helper missing");
} else {
  ok("isForeignAudioPlaying helper present");
}

const lightFn = speech.match(/private func prewarmLightPath\(\) \{[\s\S]*?\n    \}/);
if (!lightFn) {
  fail("prewarmLightPath() missing (other-audio branch)");
} else {
  ok("prewarmLightPath() present");
  const body = lightFn[0];
  if (/setActive\s*\(|setCategory\s*\(|activateSessionForSpeech\s*\(/.test(body)) {
    fail("prewarmLightPath must not activate or configure AVAudioSession");
  } else {
    ok("prewarmLightPath does not touch session activation");
  }
  if (!body.includes("AVAudioEngine()")) {
    fail("prewarmLightPath should prepare engine shell without starting");
  } else {
    ok("prewarmLightPath prepares engine shell");
  }
  if (!body.includes("deactivateSessionNotifyingOthers")) {
    fail("prewarmLightPath should release a prior full-prewarm session");
  } else {
    ok("prewarmLightPath releases prior full prewarm");
  }
}

const fullFn = speech.match(/private func prewarmFullPath\(\) \{[\s\S]*?\n    \}/);
if (!fullFn) {
  fail("prewarmFullPath() missing (silent branch)");
} else {
  ok("prewarmFullPath() present");
  const body = fullFn[0];
  if (!body.includes("activateSessionForSpeech()")) {
    fail("prewarmFullPath must activate session when nothing else is playing");
  } else {
    ok("prewarmFullPath activates session when silent");
  }
  if (!body.includes("prewarmLightPath()")) {
    fail("prewarmFullPath should fall back to light on activation failure");
  } else {
    ok("prewarmFullPath falls back to light on failure");
  }
  if (!body.includes("engineHasUsableIO") && !speech.includes("engineHasUsableIO")) {
    fail("prewarm must guard engine I/O before prepare");
  } else {
    ok("prewarm guards engine I/O before prepare");
  }
}

if (!speech.includes("sessionQueue")) {
  fail("AVAudioSession work must use a background sessionQueue");
} else {
  ok("sessionQueue present for off-main activation");
}
if (!speech.includes("configureAndActivateSessionSync")) {
  fail("configureAndActivateSessionSync missing (off-main setActive)");
} else {
  ok("configureAndActivateSessionSync present");
}
if (!speech.includes("safeRemoveTap")) {
  fail("safeRemoveTap missing (idempotent teardown)");
} else {
  ok("safeRemoveTap present");
}
if (!speech.includes("AVAudioEngineConfigurationChange")) {
  fail("must observe AVAudioEngineConfigurationChange");
} else {
  ok("observes AVAudioEngineConfigurationChange");
}
if (!speech.includes("engineHasUsableIO")) {
  fail("engineHasUsableIO guard missing");
} else {
  ok("engineHasUsableIO guard present");
}
if (!speech.includes("sessionInputAvailable")) {
  fail("sessionInputAvailable guard missing");
} else {
  ok("sessionInputAvailable guard present");
}

const routeFn = speech.match(/func prewarmAudioPath\(\) \{[\s\S]*?\n    \}/);
if (!routeFn) {
  fail("prewarmAudioPath body missing");
} else {
  const body = routeFn[0];
  if (!body.includes("isForeignAudioPlaying()")) {
    fail("prewarmAudioPath must branch on isForeignAudioPlaying()");
  } else {
    ok("prewarmAudioPath branches on foreign audio");
  }
  if (!body.includes("prewarmLightPath()") || !body.includes("prewarmFullPath()")) {
    fail("prewarmAudioPath must call both light and full branches");
  } else {
    ok("prewarmAudioPath routes to light and full");
  }
  // Router itself must not call setActive/setCategory directly.
  if (/setActive\s*\(|setCategory\s*\(/.test(body)) {
    fail("prewarmAudioPath router must not call setActive/setCategory directly");
  } else {
    ok("prewarmAudioPath router has no direct session calls");
  }
}

if (!speech.includes("func releaseIdlePrewarmSession()")) {
  fail("releaseIdlePrewarmSession() missing");
} else {
  ok("releaseIdlePrewarmSession() present");
}

const releaseFn = speech.match(/func releaseIdlePrewarmSession\(\) \{[\s\S]*?\n    \}/);
if (!releaseFn) {
  fail("releaseIdlePrewarmSession body missing");
} else if (!releaseFn[0].includes("deactivateSessionNotifyingOthers")) {
  fail("releaseIdlePrewarmSession must deactivate with notify others");
} else {
  ok("releaseIdlePrewarmSession deactivates notifying others");
}

// setActive(true) only inside activateSessionForSpeech
const setActiveTrues = [...speech.matchAll(/setActive\(\s*true/g)];
if (setActiveTrues.length === 0) {
  fail("setActive(true) missing from session activation");
} else {
  ok(`setActive(true) sites: ${setActiveTrues.length}`);
}

const activateFn = speech.match(
  /private func activateSessionForSpeech\(\) async throws \{[\s\S]*?\n    \}/
);
if (!activateFn) {
  fail("activateSessionForSpeech() async missing");
} else {
  ok("activateSessionForSpeech() async exists");
  if (!activateFn[0].includes("sessionQueue")) {
    fail("activateSessionForSpeech must dispatch onto sessionQueue");
  } else {
    ok("activateSessionForSpeech uses sessionQueue");
  }
}

const syncActivate = speech.match(
  /nonisolated private static func configureAndActivateSessionSync\(\) throws \{[\s\S]*?\n    \}/
);
if (!syncActivate) {
  fail("configureAndActivateSessionSync() missing");
} else {
  ok("configureAndActivateSessionSync() exists");
  if (!syncActivate[0].includes(".mixWithOthers")) {
    fail("configureAndActivateSessionSync should prefer mixWithOthers");
  } else {
    ok("configureAndActivateSessionSync prefers mixWithOthers");
  }
  if (!syncActivate[0].includes(".duckOthers")) {
    fail("configureAndActivateSessionSync should keep duckOthers fallback");
  } else {
    ok("configureAndActivateSessionSync has duckOthers fallback");
  }
}

// Ensure no setActive(true) outside the off-main sync activator
const withoutActivate = speech.replace(
  /nonisolated private static func configureAndActivateSessionSync\(\) throws \{[\s\S]*?\n    \}/,
  "nonisolated private static func configureAndActivateSessionSync() throws { /* stripped */ }"
);
if (/setActive\(\s*true/.test(withoutActivate)) {
  fail("setActive(true) found outside configureAndActivateSessionSync");
} else {
  ok("setActive(true) only inside configureAndActivateSessionSync");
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

// Home / Add: prewarm + foreground recheck + background release.
const home = fs.readFileSync(path.join(root, "AppForCheckMoney/Views/HomeView.swift"), "utf8");
const add = fs.readFileSync(path.join(root, "AppForCheckMoney/Views/AddTransactionView.swift"), "utf8");

if (!home.includes("prewarmAudioPath()")) fail("HomeView should call prewarmAudioPath");
else ok("HomeView calls prewarmAudioPath");
if (!add.includes("prewarmAudioPath()")) fail("AddTransactionView should call prewarmAudioPath");
else ok("AddTransactionView calls prewarmAudioPath");

if (!home.includes("releaseIdlePrewarmSession()")) {
  fail("HomeView must release idle full prewarm on background");
} else {
  ok("HomeView releases idle prewarm on background");
}
if (!add.includes("releaseIdlePrewarmSession()")) {
  fail("AddTransactionView must release idle full prewarm on background");
} else {
  ok("AddTransactionView releases idle prewarm on background");
}

// Foreground recheck: scenePhase .active must call prewarmAudioPath
function sceneActiveCallsPrewarm(src, label) {
  const idx = src.indexOf(".onChange(of: scenePhase)");
  if (idx < 0) {
    fail(`${label} missing scenePhase onChange`);
    return;
  }
  const window = src.slice(idx, idx + 900);
  if (!/case \.active:[\s\S]*prewarmAudioPath\(\)/.test(window)) {
    fail(`${label} must recheck prewarmAudioPath on scenePhase .active`);
  } else {
    ok(`${label} rechecks prewarm on foreground`);
  }
}
sceneActiveCallsPrewarm(home, "HomeView");
sceneActiveCallsPrewarm(add, "AddTransactionView");

if (failed) {
  console.error(`\n${failed} failure(s)`);
  process.exit(1);
}
console.log("\nAll audio-session self-tests passed.");
