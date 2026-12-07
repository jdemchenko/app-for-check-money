# CheckMoney - чеклист домена mellowapps.app

Канонический сайт: `https://checkmoney.mellowapps.app`  
Support email: `checkmoney@mellowapps.app`  
Репозиторий Pages: `jdemchenko/app-for-check-money` (workflow публикует `site/`).

## 1. DNS в Cloudflare (зона mellowapps.app)

1. DNS → Records → Add record.
2. Type: **CNAME**
3. Name: `checkmoney`
4. Target: `jdemchenko.github.io`
5. Proxy status: **DNS only** (серое облако; не Proxied).
6. Save.

Пока GitHub не подтвердит custom domain, запись может быть только CNAME. Не ставьте A-записи на `checkmoney`, если не просите иное в UI GitHub Pages.

## 2. GitHub Pages

1. Repo → **Settings** → **Pages**.
2. Build and deployment → Source: **GitHub Actions**.
3. Custom domain: `checkmoney.mellowapps.app` → Save.
4. Дождитесь DNS check (зеленая галочка).
5. Включите **Enforce HTTPS**.
6. Actions → workflow **Deploy site to GitHub Pages** → **Re-run** последнего успешного коммита с `site/` (ветка `cursor/store-pages` или после merge).

Проверка в браузере:

- `https://checkmoney.mellowapps.app/`
- `https://checkmoney.mellowapps.app/support/`
- `https://checkmoney.mellowapps.app/privacy/`
- EN: `/en/`, `/en/support/`, `/en/privacy/`

## 3. Cloudflare Email Routing

1. Cloudflare → Email → Email Routing → Enable.
2. Destination addresses → добавить личную почту Ивана → подтвердить письмо от Cloudflare.
3. Routing rules → Custom address: `checkmoney@mellowapps.app` → Send to → выбранный destination.
4. MX и TXT для routing Cloudflare обычно предлагает поставить автоматически (кнопка Add records) - согласитесь, если зона еще без почтовых MX.

Проверка: письмо на `checkmoney@mellowapps.app` должно прийти на destination.

## 4. App Store Connect

После живых URL:

| Field | Value |
| --- | --- |
| Support URL | `https://checkmoney.mellowapps.app/support/` |
| Privacy Policy URL | `https://checkmoney.mellowapps.app/privacy/` |
| Marketing URL (опционально) | `https://checkmoney.mellowapps.app/` |
| Support email (если спросят) | `checkmoney@mellowapps.app` |

Тексты витрины: `docs/app-store-connect-copy.md`.
