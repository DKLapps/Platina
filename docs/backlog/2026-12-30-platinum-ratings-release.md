---
status: blocked
type: feature
priority: 2
size: m
created: 2026-12-30
updated: 2026-12-31
needs-owner: "дождаться решения Apple по 1.3, проверить сборку на iPhone, прочитать правки политики и App Privacy"
branch: claude/platinum-ratings
---
# Выпустить оценки платин в 1.4

Зачем: оценки игроков ([решение](../decisions/2026-12-30-own-platinum-ratings.md)) написаны, но не выпущены. Пока
1.3 на проверке, ветку в `main` не вливаем: из `main` собирается исправление, если Apple вернёт версию.

Готово, когда:
- [ ] 1.3 одобрена ([задача](2026-12-22-release-1-3.md)), ветка влита в `main`;
- [ ] сервер задеплоен раньше сборки (Assistant server → `deploy`), `GET /v1/ratings?ids=NPWR10001_00` отвечает;
- [ ] владелец проверил сборку TestFlight: оценил десятку, увидел число на экране игры, удалил оценки в
  Настройках;
- [ ] политика и ответы App Privacy из «Заметок» опубликованы после «да» владельца, `docs/app-store.md` §1 и §2
  поправлены;
- [x] «Что нового» на двух языках говорит об оценках;
- [ ] на доске PostHog есть воронка `rating_shown` → `rating_given` и `rating_deck_closed` по `rated`;
- [ ] после первых 100 закрытых десяток решено, идём ли дальше.

Заметки.

**Политика, новый раздел после 2a** (EN и RU, прочитать владельцу до публикации):

> 2b. Difficulty ratings. When you rate how hard a platinum was, the app sends Platina's server your rating, the
> hours it took, the game's name, the number of its trophy list and how many trophies it has, with a code made from
> your PlayStation account number. The code keeps one rating per account; the number itself is not sent. We store that code
> and the installation key only in a scrambled form that cannot be tied to the account without the server's key. Others see
> only totals: the number of ratings and, from five of them, the average, how the ratings spread and the usual hours. Ratings are kept until you delete them: change
> or remove one on the game's page, or delete all in Settings › Privacy. Deleting the app or signing out does not
> delete them. When you open a game, the app asks the server for its ratings by the number of its trophy list,
> without the code.

> 2б. Оценки сложности. Когда вы оцениваете, насколько сложной была платина, приложение отправляет на сервер
> Platina вашу оценку, часы, название игры, номер её списка трофеев и число трофеев, а вместе с ними код,
> сделанный из номера вашего аккаунта PlayStation. Код нужен, чтобы от аккаунта была одна оценка; сам номер не
> отправляется. Код и ключ установки мы храним только в изменённом виде, который без ключа сервера не связать с аккаунтом. Другие
> видят только общие цифры: число оценок, а с пяти оценок ещё среднее, разбивку и обычные часы. Оценки хранятся, пока вы их не
> удалите: одну можно изменить или убрать на экране игры, все сразу в Настройках › Конфиденциальность. Удаление
> приложения и выход из аккаунта их не удаляют. Когда вы открываете игру, приложение спрашивает у сервера
> её оценки по номеру списка трофеев, без кода.

**App Privacy, добавить** (Data Linked to You, цель App Functionality, не трекинг): *User Content → Other User
Content* — оценка и часы; *Identifiers → User ID* — уже есть для уведомлений, теперь и код из номера аккаунта.

Проверить на устройстве то, чего не видно в симуляторе: подпись App Attest у голоса, оценка без сети и её
отправка после синхронизации.

Дальше, если порог пройден: свои числа вместо Stratege в «Быстрых платинах» и у Плати, «сколько часов хватит вам»,
страницы игр на сайте для поиска.
