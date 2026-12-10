---
status: approved
kind: plan
created: 2026-12-09
updated: 2026-12-09
approved: 2026-12-09
tasks: [2026-12-09-catalog-search]
---
# Поиск по каталогу PlayStation и карточка чужой игры

Одобрено владельцем 2026-12-09: вариант «PSN + Stratege, гайд по кнопке».

## Что есть в PSN

- Поиск каталога: GraphQL `metGetContextSearchResults` (сохранённый хэш приложения PlayStation,
  как у Game Help; так же ищет PSNAWP). Ответ: концепты игр с названием, платформами, картинками
  магазина и товаром по умолчанию; id товара несёт id игры (`PPSA01284_00`, `CUSA…`).
- Трофеи любой игры: `trophy/v1/npCommunicationIds/{NPWR}/trophyGroups/all/trophies` без
  пользователя.
- Связь id игры → `NPWR` (`users/{id}/titles/trophyTitles?npTitleIds=`) и редкость трофеев
  Sony отдают только для аккаунта, который играл.

## Как сделано

1. **Сервер** `GET /v1/catalog/stratege?name=…&platform=PS5` (без модели и без App Attest, как
   чтение готового гайда): ищет страницу Stratege по названию (до шести страниц: два написания,
   название без издания, PS5 и PS4), берёт `NPWR` из картинок трофеев, сводку платины и редкость
   PSN каждого трофея. Ответ и промах — в KV (14 и 3 дня); разобранная страница ложится и под
   ключ гайда, так что гайд потом её не качает.
2. **PSNKit**: `searchCatalog(_:)` и `catalogTrophies(npCommunicationId:npServiceName:)`.
3. **Приложение**: в поиске вкладки «Игры» под своими играми — раздел «В PlayStation Store»
   (запрос после паузы в наборе). Своя игра (по id игры из списка сыгранного или по найденному id списка трофеев)
   открывает экран игры, чужая — `CatalogGameView`: арт, платформы, оценка Stratege, гайд Плати
   по кнопке (`GuideSection` на любой игре), трофеи по группам.
