---
status: blocked
type: chore
priority: 2
size: s
created: 2026-11-26
updated: 2026-12-08
pr: 16
needs-owner: "заполнить контакт и тестовый аккаунт в App Review Information, добавить в App Privacy «User ID»"
---
# 1.1: страница в App Store Connect

Зачем: у 1.1 новые данные и платформа: страница 1.0 их не описывает.

Готово, когда:
- App Privacy содержит «User ID»;
- в описании «PS5 и PS4»;
- заметки для ревью обновлены (docs/app-store.md §2 и §4).

Заметки: Из раздела «Этапы» плана приложения ([архив](../archive/plans/2026-11-20-stages.md)), дословно: «Для страницы 1.1 в App Store Connect: App Privacy «User ID», «PS5 и PS4» в описании, заметки для ревью (docs/app-store.md §2 и §4).»

Тексты, версия 1.1 и заметки — в `appstore/metadata.json` (PR #16). 2026-12-08 воркфлоу App
Store записал версию 1.1, описания и ключевые слова (пробный прогон после записи: «as wanted»).
Заметки не записались: App Store Connect ждёт контакт для ревью; после него — воркфлоу с
`parts: review`. App Privacy API не пишет, это руками.
