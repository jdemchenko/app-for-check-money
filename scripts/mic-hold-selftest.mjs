#!/usr/bin/env node
/**
 * Mirrors MicHoldSession thresholds / phase transitions.
 * Lock = trailing (right in LTR) slide; cancel = leading (left in LTR) on release.
 * Keep in sync with AppForCheckMoney/Services/MicHoldSession.swift.
 */

const LOCK = 72;
const CANCEL = 72;
const LOCK_RELEASE = 1.0;
const HINT_START = 0.22;

function session() {
  return { phase: "idle", tx: 0, ty: 0 };
}

function lockProgress(s) {
  if (s.phase === "locked") return 1;
  if (s.phase !== "holding") return 0;
  return Math.min(1, Math.max(0, s.tx / LOCK));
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
  if (tx >= LOCK) {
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
  if (s.tx >= LOCK * LOCK_RELEASE) {
    s.phase = "locked";
    s.tx = 0;
    s.ty = 0;
    return "locked";
  }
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
  check(showLockHint(s) === true, "lock affordance visible immediately on hold");
  check(touchEnded(s) === "finished", "release without swipe finishes");
  check(s.phase === "idle", "idle after release finish");
}

{
  const s = session();
  touchBegan(s);
  check(touchMoved(s, LOCK * 0.15, 0) == null, "small right does not lock");
  check(lockProgress(s) < HINT_START, "pull animation still below ramp fraction");
  check(showLockHint(s) === true, "lock chrome still visible below ramp");
  check(touchMoved(s, LOCK * 0.55, 0) == null, "mid slide still holding");
  check(lockProgress(s) >= HINT_START, "hint progress after partial slide");
  check(touchMoved(s, 0, -LOCK) == null, "upward swipe no longer locks");
  check(s.phase === "holding", "still holding after upward swipe");
  check(touchMoved(s, LOCK, 0) === "locked", "trailing threshold locks");
  check(s.phase === "locked", "phase locked");
  check(showLockHint(s) === true, "lock chrome stays while locked");
  check(touchEnded(s) == null, "finger up while locked is ignored");
  check(requestStop(s) === "finished", "stop while locked finishes");
}

{
  const s = session();
  touchBegan(s);
  touchMoved(s, LOCK * 0.85, 0);
  check(s.phase === "holding", "0.85× threshold no longer locks on release");
  check(touchEnded(s) === "finished", "partial trailing release finishes (not lock)");
}

{
  // lockReleaseFactor == 1.0 → mid-drag and release-commit share the same threshold.
  const s = session();
  touchBegan(s);
  check(touchMoved(s, LOCK, 0) === "locked", "full threshold mid-drag still locks");
  check(s.phase === "locked", "locked at full trailing threshold");
}

{
  const s = session();
  touchBegan(s);
  touchMoved(s, -CANCEL, 0);
  check(cancelProgress(s) >= 1, "cancel progress at threshold");
  check(touchEnded(s) === "cancelled", "leading swipe cancels on release");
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
  touchMoved(s, LOCK, 0);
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
check(swift.includes("lockReleaseFactor: CGFloat = 1.0"), "Swift lockReleaseFactor = 1.0 (full threshold)");
check(
  /translation\.width \/ Self\.lockThreshold/.test(swift),
  "Swift lockProgress uses trailing width"
);
check(
  /translation\.width >= Self\.lockThreshold/.test(swift),
  "Swift locks on trailing threshold mid-drag"
);
check(
  /lockThreshold \* Self\.lockReleaseFactor/.test(swift),
  "Swift release-on-lock uses lockReleaseFactor"
);
check(!/-translation\.height \/ Self\.lockThreshold/.test(swift), "Swift no longer locks on upward height");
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
check(speech.includes("func armSilenceFinishIfNeeded()"), "SpeechRecognizer.armSilenceFinishIfNeeded exists");
check(speech.includes("isFinishingReleaseTail"), "SpeechRecognizer exposes release-tail flag");
check(speech.includes("forceEndFromSystemEvent"), "SpeechRecognizer force-ends on interruption/route");
check(
  /lanes\.allSatisfy\(\\\.failed\)[\s\S]*?onEngineAbandoned\?\(\)/.test(speech),
  "ASR total-fail abandons MicHoldSession via onEngineAbandoned"
);
check(
  speech.includes("lightPrewarmWhenOtherAudioPlaying = true") &&
    speech.includes("fullPrewarmWhenSilent = true") &&
    speech.includes(".duckOthers") &&
    speech.includes("isOtherAudioPlaying"),
  "audio session light/full prewarm + duckOthers"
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
  "Watch dictate still does not use MicHoldSession"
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
check(home.includes("case .background:"), "HomeView abandons only on .background");
check(!/case \.background, \.inactive:/.test(home), "HomeView does not abandon on .inactive");
check(home.includes("checkMoneyDidUnlock"), "HomeView re-consumes quick-action after Face ID unlock");
check(home.includes("armSilenceFinishIfNeeded"), "HomeView re-arms silence on lock");
check(home.includes("if micSession.isHolding { return }"), "HomeView ignores stale finish during new hold");
check(
  /micGestureDisabled[\s\S]*?case \.unavailable, \.requestingPermission/.test(home),
  "HomeView micGestureDisabled does not freeze on .failed"
);
check(
  !home.includes("VoiceLockTipStore.shouldShow") && !home.includes('L10n.text("voice.lockTip")'),
  "Home has no permanent/one-shot lock tip caption"
);
check(
  !home.includes("home.quickEntryHint"),
  "Home idle chrome does not show home.quickEntryHint"
);
check(
  home.includes("width: MicHoldSession.lockThreshold * 0.55"),
  "screenshot hint mode uses trailing lock progress"
);
check(
  /consumeWidgetQuickAction[\s\S]*?beginLocked\(\)[\s\S]*?handleMicSessionEvent/.test(home),
  "widget voice routes through locked event path (60s silence)"
);

const holdUI = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/Components/HoldToTalkMicControl.swift"),
  "utf8"
);
check(
  !holdUI.includes("voice.lockHint"),
  "HoldToTalk has no under-lock caption (lock stays in locked slot)"
);
check(holdUI.includes("voice.lockRecording"), "VoiceOver lock recording action");
check(holdUI.includes("lockAffordance"), "HoldToTalk shows trailing lock affordance");
check(
  holdUI.includes("session.isHolding || session.isLocked"),
  "lock affordance shared across holding and locked"
);
check(
  holdUI.includes("symbolEffect(.replace)") || holdUI.includes(".symbolEffect(.replace)"),
  "open→closed lock morphs in place"
);
check(
  !holdUI.includes("(1 - session.lockProgress) * -6"),
  "lock affordance has no drag X-offset that shifts the target"
);
check(!holdUI.includes("stopButton"), "Locked mode has no separate Stop capsule");
check(
  /width: MicHoldSession\.lockThreshold/.test(holdUI),
  "VoiceOver lock action slides trailing threshold"
);
check(
  !holdUI.includes('offset(y: compact ? -72 : -88)'),
  "lock chrome no longer sits above mic (balance header clear)"
);
check(holdUI.includes("highPriorityGesture"), "HoldToTalk uses highPriorityGesture vs ScrollView");
check(holdUI.includes("Haptics.micDown()"), "HoldToTalk fires haptic on finger-down");
check(/minWidth: compact \? 72 : 88/.test(holdUI), "HoldToTalk enlarged hit target");
check(holdUI.includes("allowsHitTesting(false)"), "lock/cancel chrome is not hit-testable");
check(
  /\.onEnded \{ _ in\s*\/\/[^\n]*\s*\/\/[^\n]*\s*guard session\.isHolding else/.test(holdUI) ||
    /\.onEnded \{ _ in\s*guard session\.isHolding else/.test(holdUI),
  "finger-up completes hold even when disabled mid-gesture"
);
check(
  !/\.onEnded \{ _ in\s*guard !disabled else/.test(holdUI),
  "onEnded does not bail on disabled"
);

const add = fs.readFileSync(path.join(root, "AppForCheckMoney/Views/AddTransactionView.swift"), "utf8");
check(add.includes("abandonMicForBackground"), "AddTransaction abandons mic on background");
check(add.includes("case .background:"), "Add abandons only on .background");
check(add.includes("clearVoiceFilledFields"), "Add cancel clears voice-filled fields");
check(add.includes("armSilenceFinishIfNeeded"), "Add re-arms silence on lock");
check(
  /case \.unavailable\(let message\) = speech\.status/.test(add) &&
    /case \.failed\(let message\) = speech\.status/.test(add),
  "Add keeps mic on .failed (only hides on unavailable)"
);

const watchDictate = fs.readFileSync(
  path.join(root, "CheckMoneyWatch/WatchDictateView.swift"),
  "utf8"
);
check(watchDictate.includes("onDismiss:"), "Watch fallback sheet has onDismiss");
check(watchDictate.includes("cancelPresentation()"), "Watch dismiss cancels stuck dictation");
check(watchDictate.includes("WatchQuickAction.consume()"), "Watch warm dictate consumes orphan flag");

const appLock = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/AppLockService.swift"),
  "utf8"
);
check(appLock.includes("checkMoneyDidUnlock"), "AppLock posts checkMoneyDidUnlock name");

const appRoot = fs.readFileSync(
  path.join(root, "AppForCheckMoney/AppForCheckMoneyApp.swift"),
  "utf8"
);
check(appRoot.includes("checkMoneyDidUnlock"), "AppRoot posts unlock notification");

const reset = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Services/LedgerDataReset.swift"),
  "utf8"
);
check(reset.includes("VoiceLockTipStore.clearForDataReset()"), "data reset clears lock tip");

const pbx = fs.readFileSync(path.join(root, "AppForCheckMoney.xcodeproj/project.pbxproj"), "utf8");
check(pbx.includes("VoiceLockTipStore.swift in Sources"), "VoiceLockTipStore in pbxproj Sources");
check(/CURRENT_PROJECT_VERSION = 214;/.test(pbx), "build number is 214");

const micBlock = home.slice(home.indexOf("private var quickMic"), home.indexOf("private var micGlyphName"));
check(
  /private var micSubtitle: String\?/.test(home),
  "Home micSubtitle is optional (session-only)"
);
check(
  /if let micSubtitle/.test(micBlock),
  "Home renders micSubtitle only when present"
);
check(
  !/home\.quickEntryHint/.test(micBlock) && !/voice\.lockTip/.test(micBlock),
  "Home quickMic has no idle coach captions"
);

const addVoice = add.slice(add.indexOf("private var voiceBlock"), add.indexOf("private var formBlock"));
check(
  !addVoice.includes('L10n.text("voice.hint")') &&
    !addVoice.includes('L10n.text("home.quickEntryHint")'),
  "Add sheet voice block has no permanent coach captions"
);

const settings = fs.readFileSync(
  path.join(root, "AppForCheckMoney/Views/SettingsView.swift"),
  "utf8"
);
check(
  settings.includes('accessibilityIdentifier("settings.showOnboarding")') &&
    !settings.includes("settings.debug.onboarding"),
  "Settings About exposes Show intro outside DEBUG"
);
check(
  !settings.includes("settings.languageAndThemeHint") &&
    !settings.includes("settings.budgetsSectionHint"),
  "Settings drops redundant language/budgets coach footers"
);

const ru = fs.readFileSync(path.join(root, "AppForCheckMoney/Resources/ru.lproj/Localizable.strings"), "utf8");
const en = fs.readFileSync(path.join(root, "AppForCheckMoney/Resources/en.lproj/Localizable.strings"), "utf8");
const be = fs.readFileSync(path.join(root, "AppForCheckMoney/Resources/be.lproj/Localizable.strings"), "utf8");
for (const key of ["voice.lockHint", "voice.lockTip", "voice.lockRecording", "voice.stop"]) {
  check(ru.includes(`"${key}"`), `ru has ${key}`);
  check(en.includes(`"${key}"`), `en has ${key}`);
  check(be.includes(`"${key}"`), `be has ${key}`);
}
check(ru.includes("Вправо, чтобы закрепить"), "ru lockHint copy");
check(en.includes("Right to lock"), "en lockHint copy");
check(be.includes("Управа, каб замацаваць"), "be lockHint copy");
check(
  /onboarding\.v2\.capture\.step1" = "[^"]*замочку/.test(ru),
  "ru onboarding capture step1 covers lock gesture"
);
check(
  /onboarding\.v2\.capture\.step1" = "[^"]*lock/.test(en),
  "en onboarding capture step1 covers lock gesture"
);
check(
  /onboarding\.v2\.capture\.step1" = "[^"]*замка/.test(be),
  "be onboarding capture step1 covers lock gesture"
);
check(ru.includes('"voice.stop" = "Остановить запись"'), "ru VO stop label");
check(en.includes('"voice.stop" = "Stop recording"'), "en VO stop label");
check(be.includes('"voice.stop" = "Спыніць запіс"'), "be VO stop label");
check(!ru.includes("нажмите стоп или корзину"), "ru locked hint no orphan Stop capsule");
check(!en.includes("tap stop or trash"), "en locked hint no orphan Stop capsule");
check(!/"voice\.lockHint" = "[^"]*ё/.test(ru), "ru lockHint has no yo");
check(!/"voice\.lockTip" = "[^"]*ё/.test(ru), "ru lockTip has no yo");
check(!/"home\.quickEntryLocked" = "[^"]*ё/.test(ru), "ru quickEntryLocked has no yo");
check(!/"voice\.stop" = "[^"]*ё/.test(ru), "ru voice.stop has no yo");
check(!/"onboarding\.v2\.capture\.step1" = "[^"]*ё/.test(ru), "ru onboarding step1 has no yo");

if (failed) {
  console.error(`\nmic-hold-selftest: ${failed} failure(s)`);
  process.exit(1);
}
console.log("\nmic-hold-selftest: all passed");
