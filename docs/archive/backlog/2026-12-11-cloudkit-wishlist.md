---
status: done
type: chore
priority: 2
size: s
created: 2026-12-11
updated: 2026-12-11
pr: 46
---
# Выкатить схему CloudKit со списком «Хочу платину»

Зачем: «Хочу платину» хранит игры в новой записи данных человека `WishlistRecord`. Без неё в
Production список в сборках TestFlight и App Store живёт только на одном устройстве и не
переживает переустановку.

Готово, когда:
- Actions → CloudKit schema → `export` показывает `CD_WishlistRecord` в Development и в
  Production;
- проверка на двух устройствах перенесена в задачу
  [2026-11-26-cloudkit-production.md](../../backlog/2026-11-26-cloudkit-production.md).

Заметки: схема в `ios/CloudKit/schema.ckdb`; в Development её заливает Actions → CloudKit schema
→ `import`. В Production переносит только владелец: CloudKit Console → контейнер
`iCloud.dakacom.Platina` → Deploy Schema Changes ([testflight.md](../../testflight.md)). Выкатить
до отправки 1.2 на ревью ([release.md](../../release.md), шаг 4).

Выкачено владельцем 2026-12-11; `export` (прогон 48833632017) показал `CD_WishlistRecord` в Production.
