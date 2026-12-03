---
status: blocked
type: chore
priority: 2
size: s
created: 2026-11-26
updated: 2026-12-03
needs-owner: "на сборке из TestFlight создать заметку и увидеть её на втором устройстве"
---
# Выкатить схему CloudKit в продакшен

Зачем: без схемы в продакшене iCloud в сборках TestFlight и App Store не сохраняет данные человека.

Готово, когда:
- текущая схема в Production (2026-12-03: владелец выкатил в CloudKit Console, `export`
  workflow CloudKit schema показал Production = Development = `ios/CloudKit/schema.ckdb`);
- заметка на втором устройстве из TestFlight появляется на первом.

Заметки: Из раздела «Этапы» плана приложения ([архив](../archive/plans/2026-11-20-stages.md)), дословно: «Выкатить схему CloudKit в продакшен (iCloud в TestFlight).» Как: [testflight.md](../testflight.md).
