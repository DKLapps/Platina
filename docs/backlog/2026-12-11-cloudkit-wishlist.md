---
status: blocked
type: chore
priority: 2
size: s
created: 2026-12-11
updated: 2026-12-11
needs-owner: "выкатить тип CD_WishlistRecord в Production в CloudKit Console (Deploy Schema Changes)"
---
# Выкатить схему CloudKit со списком «Хочу платину»

Зачем: «Хочу платину» хранит игры в новой записи данных человека `WishlistRecord`. Без неё в
Production список в сборках TestFlight и App Store живёт только на одном устройстве и не
переживает переустановку.

Готово, когда:
- Actions → CloudKit schema → `export` показывает `CD_WishlistRecord` в Development и в
  Production;
- игра, добавленная в «Хочу платину» на одном устройстве, видна на втором (сборка из TestFlight).

Заметки: схема в `ios/CloudKit/schema.ckdb`; в Development её заливает Actions → CloudKit schema
→ `import`. В Production переносит только владелец: CloudKit Console → контейнер
`iCloud.dakacom.Platina` → Deploy Schema Changes ([testflight.md](../testflight.md)). Выкатить
до отправки 1.2 на ревью ([release.md](../release.md), шаг 4).
