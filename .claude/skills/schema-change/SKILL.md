---
name: schema-change
description: Изменить схему данных Platina (SwiftData и CloudKit) — новая модель или поле, что можно менять, schema.ckdb, выкатка в Production до выпуска, тесты. Используй, когда добавляешь или меняешь @Model в PlatinaStore.
---

# Смена схемы данных

Модели — `ios/Packages/PlatinaKit/Sources/PlatinaStore/Models.swift`, списки моделей и контейнер —
`LibraryStore.swift`. Что где хранится — [architecture.md](../../../docs/architecture.md), «Модель
данных».

## Какое хранилище

- **Кэш** (`cacheModels`): всё, что можно скачать заново. `.unique` можно. Хранилище, которое
  новая версия не открыла, `makeContainer` удаляет и создаёт заново. Новую модель добавь и в
  `eraseCache`: выход из PSN стирает всё скачанное. CloudKit не трогается, дальше только тесты и
  документы.
- **Данные человека** (`userModels`, iCloud): всё, что человек ввёл или отметил. Дальше — весь
  список ниже.

## Данные человека: только добавлять

- Новая модель или новое поле: у поля значение по умолчанию или `Optional`, без `.unique`, на
  игру — по id, а не связью.
- Не удалять, не переименовывать и не менять тип поля или модели: старые версии приложения пишут
  в ту же базу iCloud, а Production CloudKit не даёт удалить или изменить выкаченное поле.
- `VersionedSchema` и плана миграции в проекте нет: SwiftData сам открывает старое хранилище после
  добавлений. Изменение, которому нужна своя миграция, сначала согласуй с владельцем: если
  хранилище не откроется, `makeContainer` попробует его без iCloud, а потом приложение
  запустится с пустым хранилищем в памяти.

## Шаги

1. Модель в `Models.swift`, её место в `userModels`, запись и чтение — только через `LibraryStore`.
2. `ios/CloudKit/schema.ckdb`: тип `CD_<Модель>` или поле `CD_<поле>` по образцу соседних
   (строка `STRING`, число `INT64` или `DOUBLE`, дата `TIMESTAMP`, массив и `Data` — `BYTES`; у типа
   есть `CD_entityName` и служебные поля `___…` с `GRANT`).
3. Тесты в `Tests/PlatinaStoreTests` (`makeContainer(inMemory: true)`; образец —
   `WishlistStoreTests`): запись, повтор, удаление. Идут на симуляторе в CI. Открытие старого
   хранилища тестом не покрыто: поставь новую сборку поверх версии из App Store и проверь, что
   данные на месте.
4. Development: Actions → **CloudKit schema** → `import`, потом `export`: новый тип в Development.
5. Production — до отправки версии на ревью ([release.md](../../../docs/release.md), шаг 4): только
   кнопка Deploy Schema Changes в CloudKit Console, её нажимает владелец, это изменение продакшена.
   Нельзя отменить, поэтому сначала сверь `schema.ckdb`. Затем `export`: Production = Development.
   Как и чем — [testflight.md](../../../docs/testflight.md), «iCloud в сборках TestFlight». Пока шаг не
   сделан, это задача в `docs/backlog/` с `needs-owner`.
6. Документы тем же PR: таблица в `docs/architecture.md`; если появился новый вид данных —
   `docs/app-store.md` §1 и политика (`docs/public/privacy-policy.html`).
