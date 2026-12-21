# CheckMoney voice parser coverage

Updated for `main` after CM-65 follow-up (parser money-trust). Category priority (64+):
**explicit name > learned rule > semantic alias to an existing category > built-in keywords / cues.**

Ivan rule: always prefer an existing category (built-in or user), including semantic closeness. Create a new default category only when nothing close exists; no near-duplicate ids/names (ru/en/be). Learned weights only for existing ids.

Status: **OK** · **Partial** · **Gap** · **Later**

| # | Section | Status | Notes |
|---|---------|--------|-------|
| 1 | Object + amount | OK / Partial | Digits + currency OK; slang amounts Partial→65 |
| 2 | Multi и / comma / plus | OK | **плюс/plus** in 65 |
| 3 | Verbs | Partial | потратил/купил OK; ушло/стоило via lexicon cost verbs |
| 4 | за / на / по | Partial | за/на OK; «по N» Later |
| 5 | Decimals / kopecks | OK | Decimal comma #141; kopecks #142 |
| 6 | Spelled + slang | OK / Partial | полтинник/сотка; полтора / полторы тысячи / миллион |
| 7 | Dates / day-part | OK / Partial | Day-parts + relative days; clock time stripped so it is not the amount |
| 8 | Explicit categories | Partial | |
| 9 | Accounts / wallets | OK | с карты / наличными |
| 10–16 | Income / debts / budgets / recurring / FX / colloquial / corrections | Partial | Income/FX/monthly recurring OK; debt/budget/correction confirm, no silent entity write |
| 17 | Combined | Partial | |
| 18–22 | Currency variants / cases / EN-BE / edges / Apple Pay phrases | Partial | EN phrases + BE fold via ru-RU; Apple Pay is Shortcuts, not this parser |
| 23 | Watch shorts | OK | Shared parseMany |
| 24–29 | Entity types | Partial | Goal top-up + account mention; debt/budget entity apply still confirm-only |
| 30 | Real mixed speech | Partial | Fillers stripped in 65 |

## Seed categories added in build 65

| id | Name (ru / en) | Why |
|----|----------------|-----|
| `pets` | Питомцы / Pets | No close existing bucket (not food/health/other) |
| `education` | Образование / Education | Kids/school/tutor not covered without stuffing «Другое» |

**Not created (mapped to existing instead):**
- Кафе/рестораны → `food` (Еда)
- Маркетплейсы / WB / Ozon → `shopping` (Одежда / purchases keywords)
- ЖКХ / коммуналка → `housing`
- Связь / МТС / А1 / life → `telecom`
- Спортзал → `health`

## Дополнения воркера (real dictation)

Patterns beyond Ivan's numbered list, from BY/RU on-the-go speech:

| Pattern | Example | Expected |
|---------|---------|----------|
| Fillers | «ну короче типа кофе 5» | amount 5, food, fillers stripped |
| Ignore change talk | «такси 12 сдачу не брал» | amount 12, no negative |
| BY/RU merchants | «евроопт 80», «соседи 40», «пятерочка 25», «магнит 30» | food |
| Marketplaces | «wildberries 60», «озон 45» | shopping |
| Rideshare | «яндекс го 8» | transport |
| Carriers | «мтс 15», «а1 20» | telecom |
| Tips | «кофе 5 плюс чаевые 3» | 2 rows (food + tip/other) |
| Slang amounts | «такси полтинник», «продукты сотка» | 50 / 100 |
| Pets | «корм для кота 20» | pets (new seed) |
| Education | «репетитор 40» | education (new seed) |
| Afternoon | «днем обед 25» | dayPart afternoon |
| Relative | «неделю назад такси 12» | dayOffset -7 |
| Card/cash | «кофе 5 с карты» | payment → card-like account when present |

## Watch ↔ phone parity (build 66)

| Piece | Phone | Watch | Transport |
|-------|-------|-------|-----------|
| SharedVoiceParser / Matcher / AmountWords / VoiceLexicon (embedded) | Sources | Sources (watchkitapp) | same binary code |
| `voice_lexicon.json` | repo file only | not in bundle | embedded in SharedVoiceSettings |
| Categories (incl. pets/education keywords) | SwiftData | `WatchSnapshot.categories` | WCSession applicationContext |
| Learned weights | UserDefaults+Documents | `WatchSnapshot.learnedCategoryWeights` → `SharedCategoryLearning.replaceAll` | WCSession |
| Accounts for с карты / наличными | SwiftData | `WatchSnapshot.accounts` + `applyAccountMention` | WCSession |
| WatchPendingAdd | merge on phone | categoryId + date + accountId | sendMessage + transferUserInfo |
| Phrase-table selftests | HomeView DEBUG | WatchDictateView DEBUG → same `SharedVoiceParser.debugSelfCheck` | — |

## Regression checklist

- [ ] DEBUG `VoiceParser.debugSelfCheck` / WatchDictate DEBUG (same phrase table)
- [ ] Watch `кофе 5 и такси 12` + `кофе 5 с карты` (account sync)
- [ ] Finite amount guards (63)
- [ ] No auto-create of cafe/marketplace duplicates
- [ ] SIWA / Face ID / Keychain / widgets / WCSession / Mac untouched by this agent
