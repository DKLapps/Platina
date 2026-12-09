---
status: in-progress
type: feature
priority: 2
size: s
created: 2026-12-09
updated: 2026-12-09
pr: 21
branch: claude/project-thread-0p0a5c
---
# Иконки Phosphor вместо символов Apple

Зачем: один стиль иконок во всём приложении, как решил владелец для DesignKit
(DesignKit `docs/decisions/2026-12-09-phosphor-icons.md`, план
`docs/plans/2026-12-09-phosphor-rollout.md`, задачи 7–9, Platina первая).

Готово, когда:
- Platina собирается с DesignKit 8.30.0 или новее, обе цели подключают `DesignKitPhosphor`.
- `designkit_lint.py tokens` не находит `system-symbol` в `ios/`.
- `DesignKitTheme.symbols = .phosphor` стоит в `PlatinaApp.init()` и в `PlatinaWidgets`.
- `docs/domains/design.md` говорит, как рисовать символ.
- Владелец посмотрел сборку TestFlight на телефоне.

Заметки: перепись — `migrate.py --rules symbols` DesignKit; App Shortcuts остаются на
символах Apple. После мержа: пресет Platina в Gallery DesignKit — `.phosphor` (шаг 6 плана).
