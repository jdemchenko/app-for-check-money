# CheckMoney - тексты App Store Connect (RU + EN)

Имя на Home Screen / в приложении: **CheckMoney**.  
Имя в App Store (RU): **CheckMoney - расходы голосом** (28 / 30).  
Bundle ID: `com.jdemchenko.AppForCheckMoney`  
Версия в проекте: marketing **1.3**, build **37** (на момент release integration).  
Primary language: **Russian** · Secondary: **English (U.S.)**  
Категория: **Finance** · Цена: **Free** · IAP: **нет**

Проверено по коду на ветке `cursor/ui-hig-pass-50c5` (без правок исходников приложения):
- речь на iPhone: только on-device (`requiresOnDeviceRecognition`), иначе ручной ввод;
- сеть: FX-цепочка `api.nbrb.by` → currency-api → `open.er-api.com`;
- книга: SwiftData local, `cloudKitDatabase: .none`;
- Face ID: опциональный lock; Keychain Sharing - снимок виджета;
- уведомления: только локальные;
- трекинг / реклама / аккаунт входа: нет.

Правила RU: без буквы «е» с точками (писалось «е»), только обычный дефис `-`, без длинных тире.

---

## Placeholder для Ивана (одно место)

| Поле | Значение |
| --- | --- |
| Support email | `{{SUPPORT_EMAIL}}` - вписать реальный адрес на `site/support/` и `site/en/support/`, затем в Connect |
| GitHub Pages base (после включения) | `https://jdemchenko.github.io/app-for-check-money/` |

### GitHub Pages - что уже пробовали и что кликнуть Ивану

Репозиторий **публичный**, но Pages еще не создан (`has_pages: false`).

1. API и Actions **не смогли** создать сайт: `403 Resource not accessible by integration` (и локальный `gh api`, и `actions/configure-pages` с `enablement: true`).
2. Workflow `.github/workflows/github-pages.yml` уже на ветке и готов публиковать папку `site/`.
3. Нужен клик владельца репо:
   - GitHub → `jdemchenko/app-for-check-money` → **Settings** → **Pages**
   - Build and deployment → Source: **GitHub Actions**
   - Затем Actions → workflow **Deploy site to GitHub Pages** → **Re-run** на последнем коммите `cursor/store-pages` (или merge в базовую ветку и push).
4. Проверить в браузере Privacy URL до Submit.

После публикации Pages:

| Connect field | URL |
| --- | --- |
| Support URL | `https://jdemchenko.github.io/app-for-check-money/support/` |
| Marketing URL | `https://jdemchenko.github.io/app-for-check-money/` |
| Privacy Policy URL | `https://jdemchenko.github.io/app-for-check-money/privacy/` |

EN-версии страниц: `/en/`, `/en/support/`, `/en/privacy/` (для Connect достаточно RU primary URL).

---

## 1. Name / Subtitle / Promo

### Russian

| Field | Text | Limit check |
| --- | --- | --- |
| Name | CheckMoney - расходы голосом | 28 / 30 |
| Subtitle | Учет трат и бюджета | 19 / 30 |
| Promotional Text | Скажи трату - она в учете. Локально на iPhone, без аккаунта и рекламы. BYN, RUB, USD, EUR, GBP. | ~95 / 170 |

Subtitle: вариант с «голосом» отброшен - слово уже в Name. Home Screen display name остается **CheckMoney** (CFBundleDisplayName).

Promotional Text (готовая строка):

```
Скажи трату - она в учете. Локально на iPhone, без аккаунта и рекламы. BYN, RUB, USD, EUR, GBP.
```

### English

| Field | Text | Limit check |
| --- | --- | --- |
| Name | CheckMoney - voice expenses | 27 / 30 |
| Subtitle | Track spend and budget | 22 / 30 |
| Promotional Text | Say the expense - it’s logged. On your iPhone, no account, no ads. BYN, RUB, USD, EUR, GBP. | ~90 / 170 |

Home Screen name stays **CheckMoney**.

```
Say the expense - it’s logged. On your iPhone, no account, no ads. BYN, RUB, USD, EUR, GBP.
```

---

## 2. Description

### Russian

```
CheckMoney - спокойный голосовой учет расходов для iPhone.

Зажмите микрофон, скажите сумму естественной фразой и подтвердите одним тапом. Без длинных форм и таблиц.

Что умеет
• Быстрый голос на Главной и полный ручной ввод
• Категории с ключевыми словами (RU и EN)
• История по дням, поиск, экспорт и импорт CSV
• Статистика за неделю и месяц
• Бюджеты, цели и регулярные платежи
• Виджет на Home Screen

Валюты
Опора на BYN. Также RUB, USD, EUR и GBP. Курсы для итогов: НБРБ, запасные currency-api и ExchangeRate-API.com (Rates by ExchangeRate-API.com); уже сохраненные суммы не переписываются.

Приватность
Книга хранится на устройстве. Распознавание речи на iPhone - только на устройстве; если оно недоступно, используйте ручной ввод. Без регистрации, без рекламы и без трекинга. Опционально - блокировка Face ID или Touch ID. Напоминания - локальные.

Бесплатно. Покупок внутри приложения нет.
```

### English

```
CheckMoney is calm voice expense tracking for iPhone.

Hold the mic, say an amount in natural language, confirm in one tap. No long forms or spreadsheets.

What you get
• Quick voice on Home plus full manual entry
• Categories with keywords (RU and EN)
• History by day, search, CSV export and import
• Week and month stats
• Budgets, goals, and recurring rules
• Home Screen widget

Currencies
BYN-first, plus RUB, USD, EUR, and GBP. Display totals use NBRB rates with currency-api and ExchangeRate-API.com fallbacks (Rates by ExchangeRate-API.com); saved amounts are never rewritten.

Privacy
Your ledger stays on device. On iPhone, speech recognition is on-device only; if that model is unavailable, use manual entry. No sign-in, no ads, no tracking. Optional Face ID or Touch ID lock. Reminders are local.

Free. No in-app purchases.
```

---

## 3. Keywords (max 100 characters, comma-separated, no spaces after commas)

Не дублировать слова из Name/Subtitle (и близкие основы).

RU Name/Subtitle уже покрывают: расходы, голосом, учет, трат, бюджета.  
EN Name/Subtitle уже покрывают: voice, expenses, track, spend, budget.

### Russian

```
микрофон,финансы,деньги,BYN,категории,история,статистика,доходы,кошелек,баланс,сбережения,касса
```

Длина: **95** символов.

### English

```
mic,finance,money,ledger,BYN,categories,history,stats,income,wallet,savings,cashflow
```

Длина: **88** символов.

---

## 4. What’s New (первый публичный релиз)

### Russian

```
Первая версия CheckMoney в App Store.

• Голосовой ввод трат на устройстве
• Ручной ввод, категории и история
• BYN и мультивалютные итоги (курсы НБРБ + запасные источники)
• Бюджеты, цели, регулярные платежи
• Виджет и опциональная блокировка Face ID
• Локальные напоминания
```

### English

```
First App Store release of CheckMoney.

• On-device voice expense entry
• Manual entry, categories, and history
• BYN-first multi-currency totals (NBRB + fallback FX sources)
• Budgets, goals, and recurring rules
• Widget and optional Face ID lock
• Local reminders
```

---

## 5. App Review Notes

### Russian (можно вставить EN-блок; ревьюеры часто читают EN - ниже EN как основной)

Используйте **English** блок в Connect (ниже). Краткая RU-справка для себя:

- Логина нет, demo-аккаунта нет.
- Голос: Home → зажать mic → «кофе 5» → отпустить.
- Разрешения: Microphone, Speech Recognition; при отказе - ручной ввод.
- Face ID: Settings → включить lock; после ухода в фон снова спросит биометрию.
- Сеть: курсы НБРБ / currency-api / open.er-api.com; офлайн тоже работает (кэш / запасные курсы).
- iCloud / family sync в этой версии не активен - не тестировать как готовый sync.

### English (вставить в Review Notes)

```
No account / no login / no demo credentials.

How to try voice:
1) Open Home.
2) Press and hold the microphone.
3) Allow Microphone + Speech Recognition if prompted.
4) Say e.g. “coffee 5” or Russian “кофе 5”, then release.
5) Confirm if a confirmation sheet appears.

If on-device speech is unavailable on the review device, use manual entry (+) - the app intentionally does not fall back to server ASR.

Face ID / lock (optional):
Settings → enable lock. Background the app, reopen - biometrics/passcode gate. While locked, URL/CSV/Siri writes are blocked.

Network:
The app may fetch FX rates from https://api.nbrb.by (primary), currency-api mirrors, and https://open.er-api.com (Rates by ExchangeRate-API.com) for display totals only. Ledger works offline with cache/fallback rates.

Not in scope for this build:
CloudKit / family Spaces sync is not enabled (local store only). Watch companion is not required for iPhone review.
```

---

## 6. App Privacy (Nutrition Labels)

Согласовано с `PrivacyInfo.xcprivacy` (`NSPrivacyTracking` = false, `NSPrivacyCollectedDataTypes` пустой) и кодом.

### Ответ в Connect

**Data Collection:** **Data Not Collected**  
(разработчик не собирает данные с устройства для своих целей; книга локальна; FX-запрос не передает пользовательский ledger; речь на iPhone не уходит на сервер.)

**Tracking:** **No**  
**Tracking domains:** нет  
**Third-party advertising:** нет  
**Developer’s advertising / marketing:** нет

Если Connect все же спросит отдельные типы «на устройстве обрабатываются, но не собираются разработчиком» - оставляйте **Not Collected**. Не заявляйте Audio Data / Financial Info как collected, пока нет выгрузки к разработчику или на его сервер.

Честные оговорки (для Privacy Policy URL, не как «collected»):
- микрофон используется локально для ASR;
- Face ID - системная биометрия;
- Keychain - локальный снимок виджета;
- api.nbrb.by / currency-api / open.er-api.com - публичные курсы без персональных полей; ExchangeRate-API требует attribution.

---

## 7. Export Compliance

**Does your app use encryption?**  
Uses HTTPS only (standard encryption for `api.nbrb.by`, currency-api CDNs, and `open.er-api.com`).  

В типичном сценарии Connect:
- **App uses encryption** → Yes (HTTPS), then
- **Exempt / only standard encryption** → **Yes** (or answer that the app only uses encryption exempt from documentation under French/US EAR rules for HTTPS)

Практический короткий ответ: **ITSAppUsesNonExemptEncryption = No** (в Info.plist ключа пока нет - ответ в Connect: приложение **не** использует non-exempt encryption; только стандартный HTTPS).

**Advertising Identifier (IDFA):** No.

---

## 8. Age Rating (анкета)

Ожидаемый итог: **4+**.

Типичные ответы для CheckMoney (Finance, без UGC-модерации, без азартных игр разработчика):

| Тема | Ответ |
| --- | --- |
| Cartoon or Fantasy Violence | None |
| Realistic Violence | None |
| Prolonged Graphic or Sadistic Realistic Violence | None |
| Profanity or Crude Humor | None |
| Horror/Fear Themes | None |
| Mature/Suggestive Themes | None |
| Medical/Treatment Information | None |
| Alcohol, Tobacco, or Drug Use or References | None |
| Simulated Gambling | None |
| Sexual Content or Nudity | None |
| Graphic Sexual Content and Nudity | None |
| Unrestricted Web Access | No |
| Gambling and Contests | None |
| Contests | No |
| Made for Kids | No |

(Точные формулировки в Connect могут чуть отличаться по годам UI - ставьте **None / No** везде, где нет соответствующего контента.)

---

## 9. Карточка приложения (этап 2) - шпаргалка

| Field | Value |
| --- | --- |
| Platforms | iOS (Watch в первый Submit - только если архив реально включает Watch и вы готовы отвечать за companion) |
| Name | CheckMoney - расходы голосом (Home Screen: CheckMoney) |
| Primary Language | Russian |
| Bundle ID | com.jdemchenko.AppForCheckMoney |
| SKU | например `checkmoney-ios` |
| Category | Finance |
| Price | Free |
| Availability | по выбору Ивана (рекомендация: Worldwide или как минимум BY/RU/прочие нужные) |

---

## 10. Что не обещать в витрине (этап 3 / 6)

- Семейный iCloud / CloudKit sync
- Server-side ASR / «облачный голос»
- Аккаунты входа, подписки, IAP
- Трекинг / реклама

---

## 11. Скриншоты (ссылка на раскадровку)

Подписи и порядок: store `docs/app-store-screenshots-draft.md` и `docs/marketing-plan.md`.  
Этот файл - только тексты Connect + Privacy/Support URL.
