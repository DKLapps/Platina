---
status: blocked
type: content
priority: 2
size: s
created: 2026-12-30
updated: 2026-12-30
needs-owner: "«да» на две строки политики: игра на консоли и нажатие на уведомление"
---
# Две строки политики: игра на консоли и нажатие на уведомление

Зачем: политика не говорит, что открытое приложение спрашивает у Sony об игре на консоли, и что статистика считает
нажатие на уведомление. Выход из PSN, Google Public DNS и RevenueCat опубликованы 30 декабря с «да» владельца.

Готово, когда:
- владелец одобрил тексты ниже;
- они стоят в `docs/public/privacy-policy.html` на обоих языках, дата вверху обновлена.

Заметки: когда выход начнёт стирать картинки и снимок виджетов
([задача](2026-12-30-sign-out-clears-pictures.md)), вернуть в раздел 7 прежние слова: «удаляет ключи Sony и всё, что
загружено из PSN».

**1. Игра на консоли (раздел 1).** `LibrarySync.console`, не чаще раза в три минуты.

- en: The app asks Sony for your games, trophies and profile and, while it is open, for the game running on your
  console, directly from your device, as any PlayStation client does.
- ru: Игры, трофеи, профиль и, пока приложение открыто, запущенную на консоли игру приложение запрашивает у Sony
  прямо с устройства, как любой клиент PlayStation.

**2. Нажатие на уведомление (раздел 6, список шагов).** Событие `notification_opened`.

- en: вместо «trophy notifications turned on or off» — «trophy notifications turned on or off or tapped».
- ru: вместо «включение и выключение уведомлений о трофеях» — «включение и выключение уведомлений о трофеях и
  нажатие на них».
