---
status: blocked
type: chore
priority: 2
size: s
created: 2026-11-26
updated: 2026-12-11
needs-owner: "на сборке из TestFlight или App Store создать заметку на одном устройстве и увидеть её на втором"
---
# Проверить iCloud между устройствами в продакшене

Зачем: схема CloudKit выкачена в продакшен 2026-12-03, но синхронизация данных человека между двумя
устройствами в продакшен-окружении ещё не проверена.

Готово, когда:
- текущая схема в Production (2026-12-03: владелец выкатил в CloudKit Console, `export`
  workflow CloudKit schema показал Production = Development = `ios/CloudKit/schema.ckdb`);
- заметка, созданная на одном устройстве, появляется на втором (обе сборки из TestFlight или
  App Store, один Apple ID).

Заметки: Новая модель данных человека потребует снова выкатить схему (это изменение продакшена:
только с согласия владельца). Из раздела «Этапы» плана приложения ([архив](../archive/plans/2026-11-20-stages.md)), дословно: «Выкатить схему CloudKit в продакшен (iCloud в TestFlight).» Как: [testflight.md](../testflight.md).
