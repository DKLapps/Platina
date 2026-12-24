---
status: active
decided: 2026-12-24
by: owner
---
# Подписка называется Platina Plus

Решение: люди везде видят Platina Plus: в приложении, в App Store, в политике конфиденциальности.
Коды остаются прежними: продукты `dakacom.Platina.pro.*`, доступ `pro` в RevenueCat, заголовок
`x-platina-pro`, события `pro_…` в PostHog, имена в коде и служебные имена (reference name) в App
Store Connect. Условия подписки — в [2026-12-21-platina-pro](2026-12-21-platina-pro.md), имя там
прежнее.

Почему: так решил владелец. Коды человек не видит; код продукта в App Store Connect изменить нельзя,
а смена остальных сломала бы проверку покупки на сервере и графики.
