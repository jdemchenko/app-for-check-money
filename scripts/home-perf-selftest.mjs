/**
 * Guard: Home scroll performance (builds 100-112 regressed with the metal header).
 *
 * Static checks on the Swift sources for patterns that made Home drop frames:
 * - live `.shadow` over metal / sheen layers (offscreen blur every scroll frame and tilt sample);
 * - the 1600 pt header bleed clipped, lit or shadowed as one huge layer;
 * - `drawingGroup` on anything that hosts glass / materials / UIKit (breaks rendering);
 * - CoreMotion sheen faster than 30 Hz, publishing on sub-pixel jitter, running while
 *   scrolled out of view or while the list scrolls;
 * - Home totals recomputed through many filtered passes over all SwiftData rows per render;
 * - `NumberFormatter()` / `DateFormatter()` built on render paths (Views, Shared);
 * - oversized bitmap assets.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const read = (rel) => fs.readFileSync(path.join(root, rel), "utf8");

let failures = 0;
function check(ok, message) {
  if (ok) {
    console.log(`PASS  ${message}`);
  } else {
    console.error(`FAIL  ${message}`);
    failures += 1;
  }
}

function walk(dir, filter, out = []) {
  const abs = path.join(root, dir);
  if (!fs.existsSync(abs)) return out;
  for (const ent of fs.readdirSync(abs, { withFileTypes: true })) {
    const rel = path.join(dir, ent.name);
    if (ent.isDirectory()) walk(rel, filter, out);
    else if (filter(ent.name)) out.push(rel);
  }
  return out;
}

/** Top-level declarations (`struct`, `enum`, `extension`, ...) as { name, text } blocks. */
function topLevelBlocks(source) {
  const lines = source.split("\n");
  const starts = [];
  lines.forEach((line, i) => {
    const m = /^(?:private |fileprivate |public |final )*(?:struct|enum|class|extension)\s+(\w+)/.exec(line);
    if (m) starts.push({ index: i, name: m[1] });
  });
  return starts.map((s, k) => ({
    name: s.name,
    text: lines.slice(s.index, k + 1 < starts.length ? starts[k + 1].index : lines.length).join("\n"),
  }));
}

/** Text of `private var|func <name>` up to the next member at the same indent. */
function member(source, name) {
  const re = new RegExp(`^(\\s*)(?:private |fileprivate )?(?:static )?(?:var|func) ${name}\\b`, "m");
  const m = re.exec(source);
  if (!m) return "";
  const indent = m[1];
  const rest = source.slice(m.index + m[0].length);
  const end = new RegExp(`^${indent}(?:@\\w+\\s+)?(?:private |fileprivate )?(?:static )?(?:var|func|let|struct|enum)\\b|^${indent}}`, "m").exec(rest);
  return m[0] + (end ? rest.slice(0, end.index) : rest);
}

const theme = read("AppForCheckMoney/Views/Components/Theme.swift");
const tilt = read("AppForCheckMoney/Views/Components/MetalTilt.swift");
const home = read("AppForCheckMoney/Views/HomeView.swift");

// --- Shadows: every live shadow on Home's surfaces must be rasterized once. ---
// Small allowed exceptions: shown only while listening, not during normal scrolling.
const shadowAllow = [
  "AppTheme.accent.opacity(0.45), radius: 8", // mic ring while listening
];
for (const [rel, source] of [
  ["Theme.swift", theme],
  ["MetalTilt.swift", tilt],
  ["HomeView.swift", home],
]) {
  const lines = source.split("\n");
  lines.forEach((line, i) => {
    if (!line.includes(".shadow(")) return;
    if (shadowAllow.some((a) => line.includes(a))) return;
    const next = lines.slice(i + 1, i + 5).join("\n");
    check(next.includes(".drawingGroup()"), `${rel}:${i + 1} shadow is rasterized with drawingGroup`);
  });
}
check(
  !/\.metalPlateEdges\([^)]*\)\s*\n?\s*\.shadow\(/.test(theme),
  "no live shadow straight over a metal plate (re-renders with every tilt sample)"
);

// --- drawingGroup only where content is plain drawing. ---
for (const [rel, source] of [
  ["Theme.swift", theme],
  ["MetalTilt.swift", tilt],
  ["HomeView.swift", home],
]) {
  for (const block of topLevelBlocks(source)) {
    if (!block.text.includes(".drawingGroup()")) continue;
    const unsafe = /glassEffect\(|Material\b|UIViewRepresentable|TextField|ScrollView|List\s*\{/.exec(block.text);
    check(!unsafe, `${rel} ${block.name}: drawingGroup without glass / materials / UIKit inside`);
  }
}

// --- Header plate: only the visible span is clipped, lit and shadowed. ---
const plate = topLevelBlocks(theme).find((b) => b.name === "MetalHeaderPlate")?.text ?? "";
check(plate.length > 0, "MetalHeaderPlate exists");
check(/metalPlateEdges\(shape, rimLight: false, cropTop:/.test(plate), "header metal edges apply to the visible span only");
check(!/\}\s*\n\s*\.metalPlateEdges\(/.test(plate), "header bleed is not clipped as one full-height layer");
check(/plateShadow[\s\S]*\.drawingGroup\(\)/.test(plate), "header shadow is a static rasterized layer");
const edges = topLevelBlocks(theme).find((b) => b.name === "MetalPlateEdges")?.text ?? "";
check(/\.drawingGroup\(\)[\s\S]*MetalRimLight/.test(edges), "plate edges flatten static metal before the moving rim light");
const brand = topLevelBlocks(theme).find((b) => b.name === "BrandMark")?.text ?? "";
check(brand.includes(".drawingGroup()"), "BrandMark masks / blur are flattened");
const mic = topLevelBlocks(theme).find((b) => b.name === "QuietInteractiveGlassCircle")?.text ?? "";
check(
  /\.shadow\([^\n]*\n[\s\S]*?\.drawingGroup\(\)[\s\S]*MetalConicSheen/.test(mic),
  "mic shadow is drawn under the sheen, not around it"
);

// --- CoreMotion sheen. ---
const interval = /static let interval: TimeInterval = ([\d.]+)\s*\/\s*([\d.]+)/.exec(tilt);
check(interval && Number(interval[1]) / Number(interval[2]) >= 1 / 30 - 1e-9, "tilt updates at most 30 Hz");
const step = /static let publishStep = ([\d.]+)/.exec(tilt);
check(step && Number(step[1]) >= 0.005, "tilt ignores sub-pixel jitter (publishStep >= 0.005)");
check(/func setScrolling\(/.test(tilt) && /guard !scrolling else \{ return \}/.test(tilt), "tilt holds still while scrolling");
check(/onScrollVisibilityChange/.test(tilt), "tilt feed stops when sheen is scrolled out of view");
check(/willResignActiveNotification/.test(tilt), "tilt feed stops in background");
check(/onScrollPhaseChange[\s\S]{0,120}setScrolling\(phase\.isScrolling\)/.test(home), "Home freezes tilt during scroll");
check(/private struct MetalTiltObserver[\s\S]*@ObservedObject var motion/.test(tilt), "only the sheen observer view subscribes to tilt");
const motionUsers = walk("AppForCheckMoney", (n) => n.endsWith(".swift")).filter((f) =>
  read(f).includes("startDeviceMotionUpdates")
);
check(
  motionUsers.length === 1 && motionUsers[0].endsWith("MetalTilt.swift"),
  "one CoreMotion feed (MetalTiltMotion)"
);

// --- Home body: one pass over the ledger per render. ---
const body = member(home, "body");
check((body.match(/makeSummary\(\)/g) ?? []).length === 1, "Home body builds HomeSummary once");
check((home.match(/for tx in transactions/g) ?? []).length === 1, "Home totals come from a single loop");
check(!/transactions\s*\n?\s*\.filter/.test(home), "Home does not filter all transactions per property");
check(!/private var (income|expense|todayExpense|monthTransactions|monthBudgetSpent)\b/.test(home), "no per-total computed properties on Home");
check(/private enum BalanceInk[\s\S]*cache\[key\]/.test(home), "balance ink measurement is cached");

// --- Aggregates: balance folded into the same loop; no second ledger walk / goals query. ---
const makeSummary = member(home, "makeSummary");
check(makeSummary.includes("signedByAccount"), "Home balance accumulates signed sums in makeSummary");
check(makeSummary.includes("openingBalance"), "Home balance adds openingBalance in the same pass");
check(!makeSummary.includes("AccountLedger.totals"), "Home makeSummary does not call AccountLedger.totals");
check(!/@Query[^\n]*MoneyGoal/.test(home) && !/@Query\(sort: \\MoneyGoal/.test(home), "Home does not @Query all goals");
check(/FetchDescriptor<MoneyGoal>/.test(home), "Home fetches goals on demand for voice parse");
check(/runHeroReveal\(to:/.test(home), "hero reveal reuses the render summary balance");
check(/maybeCelebrateBudgetUnderLimit\(budgetSpent:/.test(home), "budget celebrate takes precomputed spent");
check(!/private var balance: Double \{ makeSummary\(\)\.balance \}/.test(home), "no balance computed property that re-scans the ledger");

const widgetStore = read("AppForCheckMoney/Services/WidgetSnapshotStore.swift");
const widgetSave = member(widgetStore, "save");
check(widgetSave.includes("reloadAllTimelines"), "widget save reloads timelines once via reloadAll");
check(!/reloadTimelines\(ofKind:/.test(widgetSave), "widget save does not also reload each kind");
const widgetPublish = member(widgetStore, "publish");
check((widgetPublish.match(/for tx in transactions/g) ?? []).length === 1, "widget publish walks the ledger once");
check(!/transactions\s*\n?\s*\.filter/.test(widgetPublish), "widget publish does not multi-filter the ledger");

const rootTabs = read("AppForCheckMoney/Views/RootTabView.swift");
const appHost = read("AppForCheckMoney/AppForCheckMoneyApp.swift");
check(!/refreshAfterForeground/.test(rootTabs), "RootTabView does not duplicate Watch foreground refresh");
check(/refreshAfterForeground\(\)/.test(appHost), "AppRootHost still refreshes Watch on foreground");
check(/publishWidgetTask/.test(appHost) && /150_000_000/.test(appHost), "widget publish is debounced (~150ms)");

const didBecome = home.slice(
  home.indexOf("didBecomeActiveNotification"),
  home.indexOf("didBecomeActiveNotification") + 500
);
check(
  !/didBecomeActiveNotification[\s\S]{0,400}prewarmAudioPath\(\)/.test(home) ||
    !didBecome.includes("prewarmAudioPath()"),
  "Home does not double-prewarm on didBecomeActive (scenePhase.active is enough)"
);

// --- Formatters off render paths. ---
const renderSources = [
  ...walk("AppForCheckMoney/Views", (n) => n.endsWith(".swift")),
  ...walk("Shared", (n) => n.endsWith(".swift")),
];
const formatterHits = renderSources.filter((rel) =>
  topLevelBlocks(read(rel))
    .filter((b) => b.name !== "NumberFormatCache")
    .some((b) => /\b(NumberFormatter|DateFormatter|ISO8601DateFormatter)\(\)/.test(b.text))
);
check(
  formatterHits.length === 0,
  `no formatter construction in Views / Shared outside NumberFormatCache${formatterHits.length ? ": " + formatterHits.join(", ") : ""}`
);
check(/enum NumberFormatCache/.test(read("Shared/CurrencyAmountFormat.swift")), "amount formatter is cached");

// --- Bitmap assets. ---
const maxBytes = 400 * 1024;
const heavyAssets = walk("AppForCheckMoney/Assets.xcassets", (n) => /\.(png|jpe?g|heic)$/i.test(n))
  .filter((rel) => !rel.includes("AppIcon.appiconset"))
  .filter((rel) => fs.statSync(path.join(root, rel)).size > maxBytes);
check(
  heavyAssets.length === 0,
  `bitmap assets <= ${maxBytes / 1024} KB${heavyAssets.length ? ": " + heavyAssets.join(", ") : ""}`
);

if (failures > 0) {
  console.error(`home-perf-selftest: ${failures} failure(s)`);
  process.exit(1);
}
console.log("PASS  home-perf-selftest");
