# HIG redesign (build 68)

Goal: look and behave like stock Apple apps (Settings, Wallet, Health, Reminders). Liquid Glass only via system materials / bars / `glassEffect`, not handmade nested glass cards.

## Design tokens (`AppTheme`)

| Token | Value | Role |
| --- | --- | --- |
| `radiusControl` | 12 | Fields, chips, Sign in with Apple clip |
| `radiusGroup` | 16 | Grouped sections / list-like surfaces |
| `radiusPanel` | 20 | Rare standalone panels |
| `pageInset` | 16 | Horizontal page margin |
| `spaceTight` / `spaceItem` / `spaceGroup` / `spaceSection` | 8 / 12 / 16 / 28 | 8pt grid |
| `touchMin` | 44 | Minimum hit target |
| `buttonHeightPrimary` | 52 | Sign in with Apple / large CTAs |
| Type | system text styles | Dynamic Type via SF hierarchy |
| Color | semantic + one accent | `label` / `secondary` / grouped backgrounds |

Primary actions: `.borderedProminent` + `.controlSize(.large)`. Secondary: `.bordered`. Sheets: `.presentationDetents` + drag indicator. Lists/settings: prefer `Form` / `List` insetGrouped.

## Before / after by screen

| Screen | Before | After |
| --- | --- | --- |
| Account gate | Glass panel; mixed radii; gray glass secondary; SIWA height ~48 | System grouped background; SIWA 52 + continuous clip; secondary `.bordered` large; no guest wording |
| Bare «руб» prompt | Custom overlay card, nested glass, gray Done | Native `.sheet` + Form + checkmark rows; Done in nav bar |
| Initial balance (new) | - | Native Form sheet; opening balance only; Skip / Save |
| Home recent | Nested GlassPanel | `secondarySystemGroupedBackground` + radius 16 |
| Guest / signed-out banner | Custom glassEffect strip | Grouped secondary fill, system type |
| Lock gate | Atmosphere + quiet glass card | System grouped canvas + prominent unlock |
| Actions app-wide | Custom glass plaques (`GlassActionButton`) | System bordered / borderedProminent |
| Settings / ledger lists | Still disclosure + GlassPanel (phased) | Same tokens (radius 16); Form migration next |
| Watch dictate | Custom mic circle | Kept for glanceability; system sheets for confirm / fallback |

## Rules going forward

1. Do not nest GlassPanel inside GlassPanel.
2. Prefer Form/List for settings-like content.
3. One corner radius family per surface cluster.
4. No user-facing «Guest» / «Гость»; keys may keep `guest` internally.
5. No «ё» and no em/en dashes in localizations.
