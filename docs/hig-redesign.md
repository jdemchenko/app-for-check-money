# HIG redesign (builds 68-69)

Goal: look and behave like stock Apple apps (Settings, Wallet, Health, Reminders). Prefer system `Form` / `List` (insetGrouped), standard bars, and semantic colors. No handmade nested glass cards.

## Design tokens (`AppTheme`)

| Token | Value | Role |
| --- | --- | --- |
| `radiusControl` | 12 | Fields, chips, SIWA clip |
| `radiusGroup` | 16 | Grouped sections / list-like surfaces |
| `radiusPanel` | 20 | Rare standalone panels |
| `pageInset` | 16 | Horizontal page margin |
| `spaceTight` / `spaceItem` / `spaceGroup` / `spaceSection` | 8 / 12 / 16 / 28 | 8pt grid |
| `touchMin` | 44 | Minimum hit target |
| `buttonHeightPrimary` | 52 | Sign in with Apple / large CTAs |
| Type | system text styles | Dynamic Type |
| Color | semantic + one accent | `label` / grouped backgrounds |

Primary actions: `.borderedProminent` + `.controlSize(.large)`. Secondary: `.bordered`. Sheets: `.presentationDetents` + drag indicator.

`GlassPanel` / `liquidScreen` now map to system grouped fills (not custom glass). Prefer Form/List so they are unused.

## Before / after by screen

| Screen | Before | After (69) |
| --- | --- | --- |
| Settings | Disclosure + GlassPanel stack | Standard `Form` / insetGrouped; Pickers, Toggles, NavigationLinks |
| Account gate | Custom glass plaque | SIWA 52pt + `.bordered` secondary |
| Account | Glass panels | `Form` + SIWA / LabeledContent |
| Bare «руб» | Overlay card | Native sheet + Form + Done in nav |
| Initial balance | - | Form sheet; opening balance only |
| Stats | Scroll + GlassPanel cards | `List` sections + ProgressView |
| History | List + custom chrome | insetGrouped List on grouped background |
| Categories | List + glass editor | insetGrouped List; plain fields |
| Accounts / Goals / Debts | Scroll + GlassPanel cards | `Form` sections |
| Recurring | List + glass editor | List + Form editor |
| Home toolbar | HStack pill of icons | Separate `ToolbarItem`s |
| Tab bar | Custom animation on TabView | Standard `Tab` / TabView + tint |
| Guest banner / lock | Custom glass | Grouped fill / system canvas |
| Onboarding cards | ultraThinMaterial | secondarySystemGroupedBackground |
| Voice confirm / limits | quietGlassSurface | System fills |
| Watch dictate fallback | Custom VStack | Form + toolbar Done |
| Widgets | System widget chrome | Unchanged (already system) |

## Rules

1. Do not nest custom panels inside panels.
2. Settings-like content uses Form/List.
3. One corner radius family per cluster (12 / 16 / 20).
4. No user-facing «Guest» / «Гость».
5. No «ё» and no em/en dashes in product localizations.
