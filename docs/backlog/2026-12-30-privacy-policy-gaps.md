---
status: blocked
type: content
priority: 1
size: s
created: 2026-12-30
updated: 2026-12-30
needs-owner: "прочитать и одобрить тексты политики"
---
# Дописать в политику то, что делает 1.3

Зачем: политика обещает при выходе из PSN удалить больше, чем удаляется, и не называет Google DNS, запись о
каждой установке в RevenueCat и ещё две мелочи.

Готово, когда:
- владелец одобрил тексты ниже;
- они стоят в `docs/public/privacy-policy.html` на обоих языках, дата вверху обновлена;
- политика на [Pages](https://dklapps.github.io/Platina/privacy-policy.html) их показывает.

Заметки: ответы App Privacy от этих текстов не меняются. Таблица данных в [app-store.md](../app-store.md) §1 всё это
уже называет.

**1. Удаление (раздел 7, первое предложение).** Верно до версии, где сделана
[очистка при выходе](2026-12-30-sign-out-clears-pictures.md); с ней годится прежний текст.

- en: Signing out of PlayStation Network in Settings deletes Sony's keys and the games, trophies, profile and
  friends downloaded from PSN. Pictures already downloaded and what the widgets last showed stay on the device
  until the app replaces them or you delete it.
- ru: Выход из PlayStation Network в Настройках удаляет ключи Sony и загруженные из PSN игры, трофеи, профиль и
  друзей. Уже загруженные картинки и то, что последним показали виджеты, остаются на устройстве, пока приложение
  их не заменит или вы его не удалите.

**2. Google Public DNS (новый абзац в конце раздела 5).** `NameResolution` в `PSNKit`.

- en: If Sony's servers can't be reached, the app switches to looking up addresses through Google Public DNS over an
  encrypted connection and keeps doing so while it works. Google then sees your network address and the names of the
  servers the app connects to, not what you send there.
- ru: Если до серверов Sony не достучаться, приложение начинает узнавать адреса через Google Public DNS по
  зашифрованному соединению и продолжает так, пока это помогает. Тогда Google видит ваш сетевой адрес и имена
  серверов, к которым обращается приложение, но не то, что вы туда отправляете.

**3. RevenueCat и каждая установка (раздел 6a, после первого предложения).** `SubscriptionReports`.

- en: From version 1.3 the app also tells RevenueCat about every installation, with a subscription or without one: a
  random number, the app version, iOS version and device model, and what opened the Platina Plus screen.
- ru: С версии 1.3 приложение сообщает RevenueCat и о каждой установке, с подпиской или без неё: случайное число,
  версии приложения и iOS, модель устройства и то, откуда открыт экран Platina Plus.

**4. Игра на консоли (раздел 1).** `LibrarySync.console`, не чаще раза в три минуты.

- en: The app asks Sony for your games, trophies and profile and, while it is open, for the game running on your
  console, directly from your device, as any PlayStation client does.
- ru: Игры, трофеи, профиль и, пока приложение открыто, запущенную на консоли игру приложение запрашивает у Sony
  прямо с устройства, как любой клиент PlayStation.

**5. Нажатие на уведомление (раздел 6, список шагов).** Событие `notification_opened`.

- en: вместо «trophy notifications turned on or off» — «trophy notifications turned on or off or tapped».
- ru: вместо «включение и выключение уведомлений о трофеях» — «включение и выключение уведомлений о трофеях и
  нажатие на них».
