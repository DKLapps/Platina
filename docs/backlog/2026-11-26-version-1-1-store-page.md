---
status: blocked
type: chore
priority: 2
size: s
created: 2026-11-26
updated: 2026-12-07
pr: 16
needs-owner: "разрешить запись страницы (Actions → App Store, apply) и добавить в App Privacy «User ID»"
---
# 1.1: страница в App Store Connect

Зачем: у 1.1 новые данные и платформа: страница 1.0 их не описывает.

Готово, когда:
- App Privacy содержит «User ID»;
- в описании «PS5 и PS4»;
- заметки для ревью обновлены (docs/app-store.md §2 и §4).

Заметки: Из раздела «Этапы» плана приложения ([архив](../archive/plans/2026-11-20-stages.md)), дословно: «Для страницы 1.1 в App Store Connect: App Privacy «User ID», «PS5 и PS4» в описании, заметки для ревью (docs/app-store.md §2 и §4).»

Тексты, версия 1.1 и заметки — в `appstore/metadata.json` (PR #16), пробный прогон App Store
показал нужные изменения; App Privacy API не пишет, это руками.
