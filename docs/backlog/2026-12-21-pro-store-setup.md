---
status: blocked
type: chore
priority: 1
size: s
created: 2026-12-21
updated: 2026-12-21
needs-owner: "создать подписки в App Store Connect, цены, App Privacy (Purchases)"
---
# Запустить продажу Platina Pro

Зачем: код подписки готов, но без продуктов в App Store Connect покупать нечего, а сервер без
деплоя не знает о бесплатных лимитах.

Готово, когда:
- в App Store Connect есть группа подписок «Platina Pro» с продуктами
  `dakacom.Platina.pro.monthly` и `dakacom.Platina.pro.yearly`, ценами и 7 днями бесплатно;
- App Privacy дополнен пунктом Purchases → Purchase History (docs/app-store.md §2);
- сервер задеплоен (Actions → Assistant server → `deploy`), `/v1/health` отвечает;
- сборка TestFlight покупает подписку в песочнице, и Плати снимает лимит.

Заметки: предложенные цены — $4.99 в месяц и $34.99 в год. Подписку отправляют на ревью вместе
с версией приложения. Если версия 1.3 уже на ревью, строка о Pro в «Что нового» уезжает в 1.4.
