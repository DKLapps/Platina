---
status: blocked
type: chore
priority: 1
size: s
created: 2026-12-21
updated: 2026-12-24
needs-owner: "App Privacy (Purchases) в App Store Connect"
---
# Запустить продажу Platina Plus

Зачем: код подписки готов, но подписки в App Store Connect ждут скриншота для ревью, а сервер без
деплоя не знает о бесплатных лимитах.

Готово, когда:
- у обеих подписок есть скриншот для ревью (экран Platina Plus из сборки, которая идёт на ревью: снимок и заметка до 2026-12-24 были с Platina Pro), статус не `MISSING_METADATA`;
- App Privacy дополнен пунктом Purchases → Purchase History (docs/app-store.md §2);
- сервер задеплоен (Actions → Assistant server → `deploy`), `/v1/health` отвечает;
- сборка TestFlight покупает подписку в песочнице, и Плати снимает лимит.

Заметки: группа (служебное имя «Platina Pro», его не менять: по нему её находит `scripts/asc_metadata.py`) и обе подписки с названиями, странами, ценами и 7 днями бесплатно
созданы 2026-12-21 через API (Actions → App Store, часть `subscriptions`, appstore/metadata.json).
Цены: $4.99 в месяц и $34.99 в год. Подписку отправляют на ревью вместе
с версией приложения. Если версия 1.3 уже на ревью, строка о подписке в «Что нового» уезжает в 1.4.
