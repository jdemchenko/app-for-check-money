#!/usr/bin/env node
/**
 * Guards for video-walkthrough polish (CM-151):
 * launch screen color, deferred cold bootstrap, balance copy,
 * locale percent/dates, GBP chip, quiet voice miss, sheet chrome, deferred focus.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const read = (rel) => fs.readFileSync(path.join(root, rel), "utf8");

let failed = 0;
function check(cond, msg) {
  if (!cond) {
    console.error("FAIL:", msg);
    failed += 1;
  } else {
    console.log("ok:", msg);
  }
}

const pbx = read("AppForCheckMoney.xcodeproj/project.pbxproj");
check(/CURRENT_PROJECT_VERSION = 213;/.test(pbx), "build number is 213");

const info = read("AppForCheckMoney/Resources/Info.plist");
check(info.includes("LaunchBackground"), "UILaunchScreen uses LaunchBackground");
check(
  fs.existsSync(path.join(root, "AppForCheckMoney/Assets.xcassets/LaunchBackground.colorset/Contents.json")),
  "LaunchBackground colorset exists"
);

const app = read("AppForCheckMoney/AppForCheckMoneyApp.swift");
check(app.includes("deferredBootstrap"), "cold start defers heavy bootstrap");
check(!/init\(\)[\s\S]*CloudKitSyncMonitor\.shared\.startIfNeeded\(\)/.test(app.replace(/deferredBootstrap[\s\S]*/, "")),
  "CloudKit start not inline in init body before defer");

const ru = read("AppForCheckMoney/Resources/ru.lproj/Localizable.strings");
check(ru.includes('"home.monthCashflow" = "Баланс за месяц"'), "month cashflow copy is Баланс за месяц");
check(ru.includes("Не удалось распознать"), "voice miss copy is neutral");
check(!ru.includes("Не расслышала"), "old feminine voice miss copy removed");
check(ru.includes('"common.undo" = "Отменить"'), "undo string present");
check(!/[ёЁ]/.test(ru.match(/"home\.[^"]+"\s*=\s*"[^"]*"/g)?.join("\n") ?? ""), "home.* RU copy has no ё");

const home = read("AppForCheckMoney/Views/HomeView.swift");
check(home.includes("monthCashflowLabel"), "Home formats month balance without double minus");
check(home.includes("flashQuiet"), "recognition errors use quiet banner");
check(home.includes("offerUndo: true"), "autosave offers undo toast");
check(home.includes("undoLastVoiceSave"), "undo path exists");

const l10n = read("AppForCheckMoney/Services/L10n.swift");
check(l10n.includes("enum DateFormatCache"), "DateFormatCache present");
check(l10n.includes("setLocalizedDateFormatFromTemplate"), "day labels use cached DateFormatter");

const currency = read("Shared/CurrencyAmountFormat.swift");
check(currency.includes("static func percent"), "locale percent helper present");

const chips = read("AppForCheckMoney/Views/Components/CurrencyChipPicker.swift");
check(chips.includes('Text(verbatim: code.code)'), "currency code is plain Text(verbatim:)");
check(chips.includes("fixedSize(horizontal: true, vertical: true)"), "currency code avoids clipping");
check(chips.includes(".monospaced()"), "ISO code uses monospaced digits/letters");

const cashflow = read("AppForCheckMoney/Services/CashflowInsights.swift");
check(!cashflow.includes('+ " · " + ccy'), "daily avg no longer appends · BYN");

const rates = read("AppForCheckMoney/Services/ExchangeRateStore.swift");
check(rates.includes("formatter.locale = L10n.uiLocale"), "rates footnote uses UI locale");
check(rates.includes("dateStyle = .medium"), "rates footnote medium date (not US short)");

const stats = read("AppForCheckMoney/Views/StatsView.swift");
check(stats.includes("CurrencyAmountFormat.percent"), "stats percent uses locale helper");
check(stats.includes("StatsExportPreviewSheet") && stats.includes("showExportSheet"), "stats export preview sheet");

const theme = read("AppForCheckMoney/Views/Components/Theme.swift");
check(theme.includes("extendUnderTabBar"), "canvas can stay clear of tab bar");
check(theme.includes("struct AppSheetToolbarButton"), "shared sheet toolbar button");
check(theme.includes("struct AppSheetSegmentedPicker"), "shared sheet segmented picker");
check(theme.includes("sheetControlHeight"), "shared sheet control height");

const add = read("AppForCheckMoney/Views/AddTransactionView.swift");
check(add.includes("380_000_000"), "Add defers amount focus");
check(add.includes("AppSheetToolbarButton"), "Add uses shared toolbar buttons");
check(add.includes("AppSheetSegmentedPicker"), "Add uses shared segmented picker");

const history = read("AppForCheckMoney/Views/HistoryView.swift");
check(history.includes("AppSheetToolbarButton"), "History filters use shared toolbar");
check(
  history.includes('L10n.string("history.reset")')
    && history.includes("disabled: !hasFilterSelection")
    && /history\.reset[\s\S]{0,120}role: \.cancel/.test(history),
  "History Reset matches Close accent and disables when idle"
);

const quiet = read("AppForCheckMoney/Views/Components/QuietConfirmPanel.swift");
check(quiet.includes("typealias AppConfirmationDialog"), "AppConfirmationDialog alias defined");

if (failed) {
  console.error(`\n${failed} check(s) failed`);
  process.exit(1);
}
console.log("\nvideo-polish-selftest: PASS");
