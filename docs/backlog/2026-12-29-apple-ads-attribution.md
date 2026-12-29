---
status: blocked
type: growth
priority: 1
size: s
created: 2026-12-29
updated: 2026-12-29
branch: claude/apple-ads-attribution
needs-owner: "одобрить строку в политике, добавить ответ Advertising Data в App Privacy и войти в Apple Ads на странице RevenueCat"
---
# Связать Platina с Apple Ads

Зачем: без этого после выпуска 1.3 не видно, какая реклама приводит к покупке Platina Plus.

Готово, когда:
- [ ] приложение отдаёт RevenueCat метку Apple Ads ([analytics.md](../domains/analytics.md), «Apple Ads»),
  код в 1.3;
- [ ] политика (раздел 6a) говорит об этом, владелец текст одобрил;
- [ ] в App Privacy добавлен ответ Usage Data → Advertising Data ([app-store.md](../app-store.md) §2);
- [ ] в проекте Platina в RevenueCat подключён Apple Ads Advanced (Read Only);
- [ ] после первой рекламы в графике New Customers видно название кампании.

Заметки: решил владелец 2026-12-29. Последний пункт проверяется только после выпуска: симулятор и
TestFlight настоящей метки не дают.
