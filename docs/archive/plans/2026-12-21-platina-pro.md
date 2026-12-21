---
status: done
kind: design
created: 2026-12-21
updated: 2026-12-21
approved: 2026-12-21
tasks: [2026-12-21-platina-pro]
---
# Platina Pro

Подписка на StoreKit 2 без RevenueCat (решение 2026-12-21-platina-pro).

## Сервер

- Заголовок `x-platina-pro`: JWS транзакции из `Transaction.currentEntitlements` или пустая
  строка. Нет заголовка: старая версия приложения, лимиты Pro.
- `src/pro.ts`: проверка JWS (цепочка до Apple Root CA G3, OID, ES256, bundleId, продукт, отзыв,
  срок плюс сутки), привязка подписки к `PRO_DEVICES` ключам App Attest, бесплатная игра на ключ.
- `quota.ts`: свободный тариф — `FREE_MONTHLY_CALLS` в месяц, 402 `pro`/`calls`. Сборка гайда или
  прохождения новой игры сверх `FREE_GAMES` — 402 `pro`/`games`.

## Приложение

- `ProSigner` (PlatinaAssistant) добавляет заголовок к подписи App Attest; 402 →
  `AssistantServerError.proRequired`, код `pro` в чате, гайде и прохождении.
- `ProStore`: продукты `dakacom.Platina.pro.yearly` и `.monthly`, `Transaction.updates`,
  восстановление (`AppStore.sync`).
- `ProView`: что даёт Pro, два плана с ценой App Store и пробным периодом, восстановление,
  условия Apple и политика. Открывается из Настроек и с баннеров лимита (`.proSheet`).

## Владелец

Группа подписок и два продукта в App Store Connect, цены, пробный период, App Privacy
(Purchases), деплой сервера после мержа (задача 2026-12-21-pro-store-setup).
