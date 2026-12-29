---
status: blocked
type: chore
priority: 1
size: s
created: 2026-12-21
updated: 2026-12-29
needs-owner: "App Privacy (Purchases) в App Store Connect"
---
# Запустить продажу Platina Plus

Зачем: код подписки готов, но сервер без деплоя не знает о бесплатных лимитах, а покупку ещё не
проверяли с телефона.

Готово, когда:
- [x] статус обеих подписок `READY_TO_SUBMIT`, а не `MISSING_METADATA`;
- [x] снимок и заметка для ревью у обеих подписок говорят Platina Plus, как сборка, которая идёт на ревью;
- App Privacy дополнен пунктом Purchases → Purchase History (docs/app-store.md §2);
- сервер задеплоен (Actions → Assistant server → `deploy`), `/v1/health` отвечает;
- сборка TestFlight покупает подписку в песочнице, и Плати снимает лимит.

Заметки: группа и обе подписки с названиями, странами, ценами и 7 днями бесплатно
созданы 2026-12-21 через API (Actions → App Store, часть `subscriptions`, appstore/metadata.json).
Служебное имя группы «Platina Pro» не менять: по нему её находит `scripts/asc_metadata.py`.
Цены: $4.99 в месяц и $34.99 в год. Подписку отправляют на ревью вместе
с версией приложения. Если версия 1.3 уже на ревью, строка о подписке в «Что нового» уезжает в 1.4.

Обе подписки готовы к отправке с 2026-12-24 (`READY_TO_SUBMIT`). До этого не хватало цены в Китае, где
приложение не продаётся: App Store Connect ждёт цену во всех 175 странах, даже где подписку не продают
([разбор](https://github.com/rorkai/App-Store-Connect-CLI/pull/1747)). `scripts/asc_metadata.py` ставит
цены везде, страны продажи от этого не меняются.

Заметка и снимок для ревью стоят с 2026-12-29 (сборка 57). Поменялся экран подписки: Actions → Screenshots
(экран `pro`), потом Actions → App Store, часть `subscriptions` с `apply` и номером прогона в
`screenshots_run`; другой снимок встанет на место прежнего.
