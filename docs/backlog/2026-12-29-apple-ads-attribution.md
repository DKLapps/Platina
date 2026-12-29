---
status: blocked
type: growth
priority: 1
size: s
created: 2026-12-29
updated: 2026-12-29
branch: claude/apple-ads-attribution
pr: 101
needs-owner: "выпустить 1.3 и включить рекламу Platina в Apple Ads"
---
# Связать Platina с Apple Ads

Зачем: без этого после выпуска 1.3 не видно, какая реклама приводит к покупке Platina Plus.

Готово, когда:
- [x] приложение отдаёт RevenueCat метку Apple Ads ([analytics.md](../domains/analytics.md), «Apple Ads»),
  код в 1.3;
- [x] политика (раздел 6a) говорит об этом, владелец текст одобрил (опубликовано 2026-12-29, PR 102);
- [x] в App Privacy добавлен ответ Usage Data → Advertising Data ([app-store.md](../app-store.md) §2);
- [x] в проекте Platina в RevenueCat добавлена связь с Apple AdServices (2026-12-29; что подключён именно
  раздел Advanced, по журналу не видно);
- [ ] после первой рекламы в графике New Customers видно название кампании.

Заметки: решил владелец 2026-12-29. Последний пункт проверяется только после выпуска: симулятор и
TestFlight настоящей метки не дают.
