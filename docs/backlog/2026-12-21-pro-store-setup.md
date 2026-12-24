---
status: blocked
type: chore
priority: 1
size: s
created: 2026-12-21
updated: 2026-12-24
needs-owner: "App Privacy (Purchases) в App Store Connect"
---
# Запустить продажу Platina Pro

Зачем: код подписки готов, но подписки в App Store Connect ещё нельзя отправить на ревью
(`MISSING_METADATA`), а сервер без деплоя не знает о бесплатных лимитах.

Готово, когда:
- статус обеих подписок `READY_TO_SUBMIT`, а не `MISSING_METADATA`;
- App Privacy дополнен пунктом Purchases → Purchase History (docs/app-store.md §2);
- сервер задеплоен (Actions → Assistant server → `deploy`), `/v1/health` отвечает;
- сборка TestFlight покупает подписку в песочнице, и Плати снимает лимит.

Заметки: группа «Platina Pro» и обе подписки с названиями, странами, ценами и 7 днями бесплатно
созданы 2026-12-21 через API (Actions → App Store, часть `subscriptions`, appstore/metadata.json).
Цены: $4.99 в месяц и $34.99 в год. Подписку отправляют на ревью вместе
с версией приложения. Если версия 1.3 уже на ревью, строка о Pro в «Что нового» уезжает в 1.4.

Проверено 2026-12-24 пробным прогоном App Store (часть `subscriptions`, без записи): названия, страны,
скриншоты для ревью и 7 дней бесплатно на месте, а цены стоят в 174 странах из 175. Нет цены в Китае, где
приложение не продаётся. App Store Connect ждёт цену во всех 175 странах, даже где подписку не продают
([опыт авторов App-Store-Connect-CLI](https://github.com/rorkai/App-Store-Connect-CLI/pull/1747): статус
сменился на `READY_TO_SUBMIT` сразу после полного набора цен). `scripts/asc_metadata.py` теперь ставит
цену и там; страны продажи от этого не меняются.

Осталось: после «да» владельца запустить Actions → App Store с частью `subscriptions` и `apply`, потом
проверить статус обеих подписок. В App Store Connect подписки уже называются Platina Plus: до запуска те же
названия должны стоять в `appstore/metadata.json`, иначе он вернёт прежние.
