# Плати: ассистент и его сервер

Контракт между приложением (`ios/`) и сервером (`server/assistant/`). Основан на протоколе
ассистента Тен в Tenra (`DKLapps/Tenra`, `docs/domains/assistant.md` §8), упрощён: ответы —
Markdown-текст, а не блоки `render_reply`.

## 1. Что где

```
 Приложение                                  Сервер (Cloudflare Worker)             Anthropic
 ──────────                                  ──────────────────────────             ─────────
 AssistantConversation: цикл хода   ──POST /v1/turn (SSE)──▶  промпт, инструменты, ──▶ Claude
   инструменты на телефоне (база)  ◀── text / tool / done ──  web_search (серверный)
 GuideStore: гайд по игре           ──POST /v1/guide (SSE)──▶  Stratege.ru + Claude ──▶ Claude
                                    ◀── progress / guide ───   кэш в KV
 WalkthroughService: главы, шаги    ──POST /v1/walkthrough[/chapter] (SSE)──▶ поиск + чтение
                                    ◀── progress / walkthrough / chapter ──   страниц, кэш в KV
 AssistantAttestation: App Attest   ──/v1/attest/challenge, /v1/attest──▶ ключ в KV
```

- Ключ Anthropic только на сервере. Токены PSN на сервер не уходят никогда.
- Сервер ничего не пишет в логи о содержании: только коды статусов и ошибок. Журнал запросов
  Cloudflare выключен (`invocation_logs` в `wrangler.toml`): в адресах запросов названия игр (§10).
- Один вызов `/v1/turn` — один вызов модели. Цикл (модель просит инструмент → телефон отвечает
  → новый вызов) крутит приложение. Исключение — долгий серверный веб-поиск, поставленный
  моделью на паузу (`pause_turn`): сервер сам продолжает ход (до двух раз) и отдаёт один `done`
  со всем содержимым.

## 2. Защита и лимиты

- **App Attest**, как в Tenra: `GET /v1/attest/challenge` → `{challenge}` (одноразовый, 5 минут);
  приложение создаёт ключ `DCAppAttestService`, аттестацию с `clientDataHash = SHA256(challenge)`;
  `POST /v1/attest {keyId, attestation, challenge}`. Каждый `/v1/turn`, `POST /v1/guide` и
  `POST /v1/walkthrough[/chapter]` несёт
  заголовки `x-platina-key` (keyId) и `x-platina-assertion` (base64, подпись SHA256 тела).
  App id: `SY2L2VMQP7.dakacom.Platina`. Ответ 401 `{error: "attest", reason}`; `reason:
  "unknown_key"` — приложение делает новый ключ и повторяет один раз. Ключи и challenge — в KV
  `ATTEST`. Отказ в регистрации ключа — 400 `{error: "attestation", reason}`.
- **Симулятор и отладка**: App Attest на симуляторе не работает. Переменная Worker'а
  `DEV_TOKEN` (секрет, по умолчанию не задан): если задана, запрос с заголовком
  `x-platina-dev: <DEV_TOKEN>` проходит без App Attest (неверный токен — 401 `attest`,
  `reason: "dev_token"`; без секрета заголовок ничего не значит). В приложении —
  `PlatinaAssistantDevToken` в Info.plist (через xcconfig, только Debug).
- **Квоты** (KV `QUOTA`): вызовов модели на ключ App Attest в месяц (`MONTHLY_CALLS`, 3000),
  сборок гайда на ключ в день (`DAILY_GUIDES`, 20; гайд из кэша бесплатен), всего вызовов в день
  (`GLOBAL_DAILY_CALLS`, 3000) — предохранитель трат; сборка гайда весит в нём
  `GUIDE_CALL_WEIGHT` (50) вызовов. 429 `{error: "quota", reason: "monthly" | "daily" | "global",
  used, limit}`.
- **Platina Plus** (решения 2026-12-21-platina-pro и 2026-12-24-platina-plus-name; в коде и на сервере `Pro`): приложение шлёт в каждом подписанном запросе
  заголовок `x-platina-pro` — JWS текущей транзакции подписки StoreKit 2
  (`Transaction.currentEntitlements`, а если список пуст, последняя транзакция тарифа: `ProEntitlement`;
  `jwsRepresentation`) или пустую строку без подписки.
  Сервер (`src/pro.ts`) проверяет цепочку x5c до Apple Root CA G3 (`src/apple-root.ts`), OID
  листа и промежуточного, подпись ES256, `bundleId` (`dakacom.Platina`), продукт из
  `PRO_PRODUCTS`, отзыв и срок (`expiresDate` плюс сутки). Одна подписка — до `PRO_DEVICES` (10)
  ключей App Attest (KV `QUOTA`, `pro:<originalTransactionId>`). Без Pro: `FREE_MONTHLY_CALLS`
  (60) вызовов в месяц — 402 `{error: "pro", reason: "calls", used, limit}`; сборка гайда и
  прохождения для `FREE_GAMES` (1) игр на ключ — 402 `{error: "pro", reason: "games", limit}`
  (собранное уже и из кэша бесплатно). Нет заголовка (старая версия приложения) или
  `x-platina-dev` — лимиты Pro. `PRO_ENABLED` ("false") выключает бесплатные лимиты. Приложение
  показывает на 402 в чате карточку о лимите с кнопкой Platina Plus (`FreeLimitCard`), у гайда и
  прохождения — плашку, которая открывает её (`ProStore`, `ProView`). Остаток месяца приложение берёт
  из `quota` в `done` (§3) и показывает, когда осталось 10 или меньше.
- Выключатель `ASSISTANT_ENABLED` ("false" → 503 `disabled`). Страны, где Anthropic не работает,
  `BLOCKED_COUNTRIES` ("RU,BY") → 451 `region_unavailable`. Оба касаются `/v1/turn`, `/v1/guide`
  и `/v1/walkthrough`; `/v1/attest*` и `/v1/health` отвечают всегда.

## 3. `POST /v1/turn`

Тело:

```json
{
  "protocol": 1,
  "language": "ru",
  "messages": [ ...Messages API: user/assistant, text, tool_use, tool_result... ]
}
```

- Ограничения: тело до 256 КБ, до 80 сообщений, текстовый блок до 16 КБ, результат инструмента
  до 64 КБ; роль `system` и `cache_control` от клиента — 400 `invalid`.
- `language` — код языка приложения (`ru`, `en`, `ru-RU`…): русская локаль → ответы на
  русском, любая другая → на английском. Без него — 400 `invalid`, `reason: "language"`.
- Сервер добавляет системный промпт (характер Плати, правила спойлеров и пропускаемых трофеев,
  язык ответа = `language`), клиентские инструменты из §5, серверный `web_search` (если
  `WEB_SEARCH_ENABLED`), модель (`ASSISTANT_MODEL`), кэширование промпта.
- Первое сообщение пользователя в разговоре начинается с блока `<app_context>…</app_context>`:
  сегодняшняя дата, язык, PSN-ник и уровень, открытая игра (если чат открыт из игры) и текущая
  сессия (если идёт); `hidden_trophies: shown` и `spoilers: shown` — если человек включил в
  настройках показ скрытых трофеев и спойлеров (тогда Плати их называет, а инструменты отдают
  имена скрытых трофеев без `include_hidden_details`). Новый контекст — когда что-то из этого
  меняется.

Ответ — SSE (`text/event-stream`), события:

| Событие | Данные | Что делает приложение |
|---|---|---|
| `text` | `{"text": "…"}` | дописывает ответ в пузырь по мере генерации |
| `tool` | `{"name": "list_trophies"}` | показывает шаг «смотрю трофеи…» |
| `search` | `{"query": "…"}` | Плати ищет в интернете (серверный web_search) |
| `done` | `{"content": [...], "stop_reason": "end_turn" \| "tool_use" \| …, "usage": {...}}` | сохраняет `content` как ход ассистента без изменений; на `tool_use` выполняет инструменты и шлёт следующий вызов |
| `error` | `{"code": "…", "retryable": true}` | показывает ошибку с «Повторить» |

История только дописывается: `done.content` хранится и отправляется обратно как есть
(иначе ломаются thinking-блоки и кэш). Ошибки до потока: 400 `invalid`, 401 `attest`,
402 `pro`, 429 `quota`, 451 `region_unavailable`, 503 `disabled`.

В `done` есть ещё: `model`; `refused` (модель отказалась: `content` пуст, ход не сохранять);
`truncated` (вход инструмента обрезан `max_tokens`: не выполнять); `quota {used, limit}`;
в `usage` — `web_search_requests`. Коды `error`: `upstream_busy`, `upstream_unavailable`
(можно повторить), `bad_request`, `internal`.

## 4. Гайды: `POST /v1/guide`, `GET /v1/guide/{id}`

`GET /v1/guide/{npCommunicationId}?language=ru` → 200 с гайдом из кэша или 404.

`POST /v1/guide` (App Attest, квота гайдов) — собрать (или вернуть из кэша) гайд:

```json
{
  "protocol": 1,
  "language": "ru",
  "refresh": false,
  "game": {
    "npCommunicationId": "NPWR28536_00",
    "name": "Cult of the Lamb",
    "platform": "PS5",
    "trophySetVersion": "01.20",
    "trophies": [
      {"id": 12, "name": "Улыбка фортуны", "detail": "…", "type": "silver", "hidden": false, "groupId": "default"}
    ]
  }
}
```

Ответ — SSE: `progress {"step": "stratege" | "search" | "writing"}`, затем
`guide {…Guide…}` или `error {code, retryable}`. Кэш в KV `GUIDES` по
`{npCommunicationId}:{language}`; живёт 30 дней или до `refresh: true`.

Как сервер собирает гайд:
1. **Stratege.ru**: находит страницу игры (`stratege.ru/ps5/games/<slug>/trophies/spisok`;
   slug из названия, проверка — в путях картинок есть `npCommunicationId`, иначе поиск),
   разбирает HTML без модели: сводку из подсказки к платине (сложность, время, прохождения,
   онлайн, пропускаемые, глючные, влияние сложности), подсказки игроков к каждому трофею
   (автор, дата, «спасибо», текст), среднее время платины и % получивших.
2. **Claude** (`GUIDE_MODEL`, по умолчанию Sonnet 5.5) с web_search (PSNProfiles, PowerPyx,
   PlayStationTrophies, TrueTrophies, Reddit, YouTube) и разобранным Stratege пишет гайд через
   инструмент `save_guide` со строгой схемой. Своими словами, коротко, со ссылками на источники;
   без копирования чужих текстов целиком.

### Схема гайда

```json
{
  "gameId": "NPWR28536_00",
  "language": "ru",
  "generatedAt": "2026-11-20T10:00:00Z",
  "summary": {
    "difficulty": 4,
    "hoursMin": 10, "hoursMax": 15,
    "playthroughs": 1,
    "onlineTrophies": 0,
    "missableTrophies": 1,
    "glitchedTrophies": 0,
    "difficultyAffects": false,
    "overview": "2–4 предложения: что за платина и как к ней идти"
  },
  "steps": [
    {"title": "Шаг 1. Сюжет", "text": "…Markdown…", "trophyIds": [1, 2, 3]}
  ],
  "missable": [
    {"trophyId": 12, "note": "Сыграйте в кости со всеми до финала: после него игроки уходят"}
  ],
  "tips": [
    {"trophyId": 12, "text": "…Markdown, 1–5 предложений…", "sourceIds": ["s1", "s2"]}
  ],
  "sources": [
    {"id": "s1", "title": "Stratege.ru: подсказка от TailyMile", "url": "https://…"}
  ],
  "stratege": {
    "url": "https://stratege.ru/ps5/games/cult_of_the_lamb/trophies/spisok",
    "averagePlatinumHours": 49,
    "platinumPercent": 16.57
  }
}
```

Числа сводки, которых нет ни в одном источнике, — `null`. `trophyIds` и `trophyId` — только из
переданного списка трофеев. `stratege` — `null`, если на Stratege нет страницы игры. В
`sources` подсказки Stratege — `st<id подсказки>` со ссылкой на страницу трофея; веб-страницы —
только из результатов поиска этой сборки (сервер проверяет). Шаги и обзор не называют скрытые
трофеи (сервер проверяет); подсказки и заметки о пропускаемых — могут: приложение показывает их
по нажатию.

Коды `error` гайда: `refused` (не повторять), `invalid_guide`, `no_guide`, `truncated`,
`upstream_busy`, `upstream_unavailable` (можно повторить), `bad_request`, `internal`. Сборка,
которую модель так и не начала, квоту не тратит. Разобранная страница Stratege хранится в
`GUIDES` 14 дней (её же берёт гайд на другом языке).

## 4a. Сборка не зависит от приложения

Гайд, план и главу (§8) собирает не запрос приложения, а сборщик (`src/builds.ts`, Durable Object
`GuideBuilder`): один на гайд, план или главу, по имени ключа кэша. Worker'у Cloudflare даёт после ухода
приложения только 30 секунд ([ctx.waitUntil](https://developers.cloudflare.com/workers/runtime-apis/context/)),
а сборка идёт минуту и дольше; у будильника Durable Object свои
[15 минут](https://developers.cloudflare.com/durable-objects/platform/limits/), и после перезапуска
сервера он приходит снова.

- Запрос проходит App Attest, страну и кэш, как раньше, и только слушает сборку. Приложение ушло —
  сборка доходит до конца и ложится в KV на 30 дней.
- **Одна сборка на гайд.** Кто просит то же, пока она идёт, слушает её же с текущего шага. Квоту и
  бесплатную игру тратит только тот, кто сборку начал; остальным она бесплатна, как кэш.
- **Готовое ещё 10 минут отдаёт сам сборщик**: KV может минуту не показывать новую запись. Просьбе
  пересобрать (`refresh`) он отдаёт собранное, только если его ещё никто не получил.
- **Сбой освобождает место**: следующая просьба собирает заново. Не начала отвечать модель — квота
  возвращается, начала — нет. Сборка дольше 13 минут — `upstream_unavailable`. Перезапуск сервера
  (деплой) начинает её заново один раз, без второго списания; после второго — тоже
  `upstream_unavailable`.
- **Что хранит**: игру, её список трофеев и готовый гайд, минуты, пока нужно. Кто просил, не
  хранится.
- События потока и ошибки те же, поэтому для старых версий приложения ничего не меняется.

## 5. Инструменты на телефоне

Определения (имя, описание, JSON-схема входа) — в `server/assistant/src/tools.ts`; выполняет их
приложение (`AssistantToolkit`) по своей базе. Результат — JSON-текст в `tool_result`.

| Инструмент | Вход | Что возвращает |
|---|---|---|
| `get_profile` | — | ник, уровень, платины, трофеи по типам, часы |
| `list_games` | `filter`: `in_progress` \| `chasing` \| `platinum` \| `not_started` \| `shelved` \| `quickest` \| `all`; `limit` | игры: id, название, прогресс, трофеи, часы, статус, оценка Stratege (`stratege`: сложность, часы, `hours_left`); `quickest` — платина не взята, меньше всего часов осталось |
| `get_game` | `game_id` | игра: прогресс, группы (DLC), время, статус, сводка гайда и текущая глава прохождения, если есть |
| `list_trophies` | `game_id`; `filter`: `unearned` \| `earned` \| `all`; `type`; `group_id`; `include_hidden_details`; `limit` | трофеи: id, название, описание (у скрытых — только если `include_hidden_details`), тип, %, прогресс, дата, заметка, пропускаемый ли |
| `get_guide` | `game_id` | гайд (§4); если его нет — приложение собирает его через `/v1/guide` |
| `get_game_help` | `game_id`; `trophy_ids`? (1–5) | подсказки PlayStation (Game Help), прямо из PSN: без `trophy_ids` — какие трофеи с подсказкой (id, название — у скрытых неполученных нет, скрытый ли, получен ли); с ними — шаги каждого (заголовок, текст, есть ли видео: оно на экране трофея в приложении) |
| `get_walkthrough` | `game_id` | план прохождения (§8) с тем, где человек: обзор, прохождения, главы (id, название, описание, `state`: `done` \| `current` \| `ahead`, пропускаемое с названием трофея — у скрытых неполученных нет — и получен ли он, выборы, коллекционки, трофеи), текущая глава, зачистка, источники; если плана нет — приложение собирает его |
| `get_chapter` | `game_id`; `chapter_id`? (по умолчанию текущая) | шаги главы: id, вид, текст, `done`, `spoiler`, трофеи, номер коллекционки, есть ли картинка и видео, источник; `next_step_id`; если шагов нет — приложение собирает их |
| `set_walkthrough_progress` | `game_id`; `chapter_id`; `done_step_ids`?; `undone_step_ids`?; `chapter_done`?; `current`? | отмечает сделанное человеком; возвращает текущую главу и её следующий шаг |
| `get_sessions` | `game_id`; `limit` | прошлые сессии: даты, время, трофеи, итоги |
| `get_current_session` | — | идущая сессия: игра, время, цели, трофеи за сессию |
| `set_session_goals` | `game_id`; `trophy_ids`; `note` | ставит цели текущей (или следующей) сессии |
| `set_game_status` | `game_id`; `status`: `chasing` \| `later` \| `skip` \| `none` | меняет статус игры |
| `save_note` | `game_id`; `trophy_id`?; `text` | заметка к игре или трофею |
| `save_session_summary` | `session_id`; `summary`; `next_steps` | итог сессии в журнал |
| `show_checklist` | `game_id`; `chapter_id`; `step_ids` (1–8) | карточка: шаги главы с галочками (галочки — прогресс прохождения) |
| `show_step` | `game_id`; `chapter_id`; `step_id` | карточка шага с картинкой места и видео |
| `show_trophies` | `game_id`; `trophy_ids` (1–6) | карточки трофеев: иконка, название (скрытый неполученный — скрыт), тип, редкость, прогресс |
| `show_warning` | `kind`: `missable` \| `choice` \| `point_of_no_return` \| `glitch` \| `online` \| `other`; `title`?; `text` | плашка-предупреждение |
| `suggest_replies` | `replies` (1–4, до 40 символов) | быстрые ответы кнопками под последним ответом; нажатие отправляет текст |

Типы входов: `game_id` — строка (npCommunicationId); `trophy_id` — целое (PSN trophyId);
`trophy_ids` — массив целых, 1–6 (у `get_game_help` — 1–5); `limit` — целое; `include_hidden_details` — bool; `session_id`,
`note`, `text`, `summary`, `next_steps` — строки (`next_steps` — короткий Markdown-список).
Обязательны только `game_id` (кроме `list_games`, `get_sessions`), `trophy_ids`, `status`,
`text`, `session_id`, `summary`, `next_steps`, `chapter_id` у `set_walkthrough_progress`; остальные модель может не прислать:
`filter` у `list_games` и `list_trophies` по умолчанию `all`, `include_hidden_details` — `false`,
`get_sessions` без `game_id` — все игры. Лишних полей нет (`additionalProperties: false`).

**Инструменты показа** (`show_*`, `suggest_replies`; этап 7): приложение не читает и не меняет
данные, а рисует карточку под ответом (`ChatCard` в сообщении чата; рисуется из данных приложения,
поэтому галочки чек-листа — это прогресс прохождения) и отвечает `{"shown": true}`; неверный id —
ошибкой с подсказкой, откуда его взять. Карточки — часть ответа: ход, где модель показала только
карточки, без текста, — ответ. Быстрые ответы — одни на ответ (последний вызов заменяет прошлый)
и видны только под последним сообщением.

Новый инструмент совместим со старым приложением: неизвестное имя оно возвращает модели ошибкой
(`Unknown tool …`), и разговор идёт дальше; `PROTOCOL_VERSION` не меняется. На ошибку инструмента
показа модель пишет то же текстом (промпт).

## 6. Режимы

- **Чат** (вкладка «Плати», чат игры): вопросы, «что пройти дальше», подсказки.
- **План сессии**: по кнопке «Подобрать с Плати» приложение шлёт ход «Начинаю сессию в <игра>» — Плати
  смотрит гайд и трофеи и ставит 2–4 цели через `set_session_goals`, предупреждает о
  пропускаемых.
- **Итог сессии**: по кнопке «Подвести итог с Плати» — ход «Сессия закончена» с полученными трофеями; Плати пишет итог
  и «что дальше» через `save_session_summary`.

## 7. Настройка (один раз)

Описана в `server/assistant/README.md`: Cloudflare-аккаунт, KV-пространства (ручной запуск
`setup`), секреты `ANTHROPIC_API_KEY` (и опционально `DEV_TOKEN` из секрета репозитория
`PLATINA_DEV_TOKEN`), деплой из GitHub Actions (`.github/workflows/assistant.yml`, ручной
запуск `deploy`). Хост Worker'а (без `https://`: в xcconfig `//` — начало комментария) —
`PLATINA_ASSISTANT_HOST` в `ios/Config/Local.xcconfig` (не в git) или в
`ios/Config/Platina.xcconfig`; для симулятора там же `PLATINA_ASSISTANT_DEV_TOKEN`. Пустой хост —
вкладка Плати объясняет, что сервер не настроен.

## 8. Прохождение по главам: `/v1/walkthrough` (этап 6)

Подробно о задумке — docs/domains/plati.md, «Прохождение по главам». Сервер собирает два слоя, оба
моделью гайдов (`GUIDE_MODEL`) с `web_search` и `web_fetch`, оба в KV `GUIDES` на 30 дней:

- **план** (`walk:{npCommunicationId}:{language}`): главы игры по порядку, что в каждой можно
  пропустить, выборы, коллекционки, трофеи, трофей за главу, зачистка;
- **шаги главы** (`walk:{id}:{language}:{chapterId}`): что делать по порядку, собираются, когда
  игрок до главы дошёл. Шаги привязаны к `generatedAt` плана: пересобранный план делает их
  устаревшими (сервер их не отдаёт, приложение собирает заново).

`GET /v1/walkthrough/{npCommunicationId}?language=ru` и
`GET /v1/walkthrough/{npCommunicationId}/chapter/{chapterId}?language=ru` → 200 из кэша или 404.

`POST /v1/walkthrough` — тело как у `POST /v1/guide` (§4). `POST /v1/walkthrough/chapter` — то
же плюс `"chapterId": "c3"`. Ответ — SSE: `progress {"step": "search" | "reading" | "writing"}`,
затем `walkthrough {…}` или `chapter {…}`, или `error {code, retryable}`. Квота — как у гайдов
(`DAILY_GUIDES`, вес `GUIDE_CALL_WEIGHT`); из кэша бесплатно. Заголовок `x-platina-prompt` —
`WALKTHROUGH_PROMPT_VERSION` (он же `walkthrough_prompt` в `/v1/health`).

Как собирается: модель ищет прохождение (PowerPyx первым, затем PSNProfiles, Stratege,
PlayStationTrophies), читает одну-две страницы `web_fetch` (только сайты гайдов, до
`WALKTHROUGH_MAX_FETCHES` за вызов, страница до ~20k токенов) и сохраняет результат строгим
инструментом `save_walkthrough` / `save_chapter`. Для плана в запрос идёт гайд игры из кэша, если
он есть (его источники можно цитировать); для главы — план с отмеченной главой и его источники.
Пересказ своими словами, ничего не копируется.

### План

```json
{
  "gameId": "NPWR12345_00", "language": "ru", "generatedAt": "2026-11-23T12:00:00Z",
  "overview": "2–4 предложения: как идти к платине",
  "playthroughs": 1,
  "chapters": [
    {
      "id": "c1", "title": "Пролог", "summary": "1–2 предложения, без спойлеров",
      "missable": [{"trophyId": 4, "note": "Пощадите рыцаря в конце главы"}],
      "choices": ["Пощадить рыцаря"],
      "collectibles": [{"kind": "Реликвии", "count": 3}],
      "trophyIds": [1, 4], "completionTrophyId": 1, "playthrough": 1, "sourceIds": ["w1"]
    }
  ],
  "cleanup": "Markdown: что останется после сюжета",
  "sources": [{"id": "w1", "title": "PowerPyx: walkthrough", "url": "https://…"}]
}
```

### Шаги главы

```json
{
  "gameId": "NPWR12345_00", "language": "ru", "chapterId": "c1",
  "walkthroughGeneratedAt": "2026-11-23T12:00:00Z", "generatedAt": "2026-11-23T12:05:00Z",
  "steps": [
    {
      "id": "s2", "kind": "collectible", "text": "Markdown, 1–3 предложения",
      "trophyIds": [2], "spoiler": false,
      "collectible": {"kind": "Реликвия", "number": 1},
      "sourceId": "w1",
      "image": {"url": "https://www.powerpyx.com/wp-content/uploads/….jpg", "sourceId": "w1"},
      "video": {"youtubeId": "dQw4w9WgXcQ", "startSeconds": 95}
    }
  ],
  "sources": [{"id": "w1", "title": "PowerPyx: глава 1", "url": "https://…"}]
}
```

`kind`: `path` (куда идти), `collectible`, `choice` (выбор ради трофея), `point_of_no_return`
(дальше не вернуться — что доделать до него), `trophy`, `boss`, `tip`. Id шагов — `s1`, `s2`… по
порядку, их приложение и хранит в прогрессе.

Что проверяет сервер (как у гайда: одна просьба исправить, потом сохраняется пригодное):
- `trophyIds`, `trophyId`, `completionTrophyId` — только из переданного списка; id глав `c1`…
  уникальные, глав 1–60, шагов до 80;
- ссылки источников — только страницы, которые сборка видела (результаты поиска, прочитанные
  страницы и ссылки на них, источники гайда или плана);
- скрытые трофеи: в плане имя не появляется (заменяется на «скрытый трофей»); шаг, который
  называет или даёт скрытый трофей, — `spoiler: true` (приложение раскрывает по нажатию);
- `image` — только `https`, только если адрес был на прочитанной странице и сайт в
  `IMAGE_SOURCES` (по умолчанию `powerpyx.com,psnprofiles.com,stratege.ru,playstationtrophies.org`;
  пусто — картинок нет); иначе `null` без жалобы. Приложение грузит картинку с сайта источника
  (не хранит), с подписью источника и переходом на страницу. `web_fetch` отдаёт модели текст
  страницы без картинок (остаются логотип и шапка), поэтому после шагов сервер сам читает HTML
  до двух страниц главы с сайтов `IMAGE_SOURCES` (`src/pagemedia.ts`: картинки статьи с текстом
  перед каждой — заголовком и абзацем, — и встроенные видео YouTube) и отдельным коротким
  вызовом модели чата (`attach_media`, строгая схема) сопоставляет их шагам: только когда текст
  у картинки явно про то же место; шаги-спойлеры идут в этот вызов без текста. Прогресс —
  `progress {"step": "pictures"}`. Страница не загрузилась — шаги остаются без картинок;
- `video` — id YouTube, который был в результатах или на странице; иначе `null`.

Коды `error`: `no_walkthrough` (сначала план), `unknown_chapter`, `refused` — не повторять;
`invalid`, `no_result`, `truncated`, `upstream_busy`, `upstream_unavailable` — можно повторить;
`bad_request`, `internal`. Сборка, которую модель не начала, квоту не тратит.

**Обрыв.** На сервере сборка идёт дальше и без приложения (§4a). В приложении сборка плана и главы принадлежит `WalkthroughService`, а не экрану: закрытый экран её не
прерывает, второй запрос ждёт ту же сборку. Свёрнутое приложение просит у iOS около полминуты
(`BuildBackgroundTime`). Соединение пропало (`offline`, `timeout`) или поток кончился без ответа
(`no_answer`, код приложения; `no_result` — код сервера) — приложение спрашивает у сервера готовое
(`GET`), а если готового нет, один раз просит сборку снова. Не вышло и это — баннер с повтором.

### Инструменты прохождения, показа и фото

- **Инструменты на телефоне** (§5): `get_walkthrough`, `get_chapter`, `set_walkthrough_progress`.
  Прогресс — свои данные человека (`WalkthroughProgressRecord`: отмеченные шаги `c2/s5`, главы,
  текущая глава; iCloud), на сервер не уходит, кроме ответа инструмента. Где человек, приложение
  считает само (`WalkthroughPosition`): глава позади, если отмечена или получен её трофей за
  главу (и все главы до неё); шаг сделан, если отмечен, получены его трофеи или глава позади.
- **Инструменты показа** (этап 7, §5): `show_checklist`, `show_step`, `show_trophies`,
  `show_warning`, `suggest_replies`.
- **Фото** (этап 9): «Где я?» — фото экрана в сообщении пользователя, блок `image` с
  `source: {type: "base64", media_type: "image/jpeg" | "image/png" | "image/webp", data}` перед
  текстом; только base64 (никаких URL: сервер ничего не скачивает за человека), до
  `LIMITS.imageBase64Chars` (700 KB) на фото и не больше трёх фото в запросе (тело — до 2 MB).
  Приложение сжимает до 1280 px и держит в истории не больше двух фото (`maxKeptImages`). Сервер
  фото не хранит и не пишет в лог.

## 9. Уведомления о трофеях: `/v1/alerts` (1.1)

Пуш о каждом трофее, даже когда приложение не запущено (решение владельца 2026-11-25,
[дизайн 1.1](archive/plans/2026-11-25-platina-1.1-design.md)). Включает сам человек (Настройки →
«Уведомления о трофеях»): только тогда у сервера появляется **свой** доступ к PSN. Токены
телефона на сервер по-прежнему не уходят: приложение из `npsso` входа просит у Sony второй код
авторизации (`authorize`, как при входе) и отдаёт серверу только его; сервер меняет код на свою
пару токенов (`src/sony.ts`). Запросы подписаны App Attest, как сборки.

| Запрос | Тело | Ответ |
|---|---|---|
| `POST /v1/alerts` | `{code, pushToken, environment: "sandbox"\|"production", language: "ru"\|"en"}` | `{ok}`; `400 invalid code` — Sony не приняла код (войти снова); `502 psn_unavailable` |
| `PUT /v1/alerts/token` | `{pushToken, environment}` | `{ok}`; `404 not_subscribed` |
| `DELETE /v1/alerts` | `{}` | `{ok}`: сервер забыл всё |

`503 alerts_unavailable` — на сервере нет наблюдателей или их секретов; `/v1/health` отвечает
`alerts: true`, когда всё на месте. Уведомления не зависят от `ASSISTANT_ENABLED` и стран
(модель не вызывается).

**Наблюдатель** (`src/watcher.ts`, Durable Object `TrophyWatcher` на SQLite, один на установку —
по ключу App Attest): хранит refresh- и access-токен, запечатанные AES-GCM ключом `TOKEN_KEY`
(`src/vault.ts`), account id, push-токен и его окружение, язык и снимок списков трофеев
(у каждого — сколько получено и когда менялся). Будильник:

- **простой** — раз в 5 минут присутствие (`basicPresences`): запущена игра → **игра**;
- **игра** — раз в минуту первая страница `trophyTitles`; список, где трофеев стало больше →
  его полученные трофеи и их названия на языке человека (два запроса) → пуш. Трофеи одной
  проверки в одной игре — одним уведомлением («🏆 3 трофея · Emberfall», лучшие первыми), платина —
  всегда отдельным. После двух тихих проверок снова присутствие: игры нет → простой;
- **присутствие скрыто** (403) — списки раз в 10 минут, присутствие пробуется снова через сутки.

Первая проверка после включения только запоминает списки (старые трофеи не приходят). Sony не
принимает refresh-токен (он живёт около двух месяцев) или токен не открыть другим `TOKEN_KEY` →
один пуш «Уведомления о трофеях на паузе, войдите снова», затем всё стирается. APNs отвечает, что
токена устройства больше нет (410, `BadDeviceToken`) → всё стирается. Ошибки PSN — отступ до часа.

**APNs** (`src/apns.ts`): по токену (секреты `APNS_KEY_P8` — весь текст .p8, `APNS_KEY_ID`; команда
`SY2L2VMQP7`, тема `dakacom.Platina`), JWT ES256 живёт 50 минут; `api.sandbox.push.apple.com` для
сборок из Xcode, `api.push.apple.com` для TestFlight и App Store. В пуше, кроме текста,
`gameId` и `trophyIds` (нажатие открывает трофей, если он один, иначе игру), у платины `platinum: true`, у «войдите снова» —
`signIn: true`; `thread-id` — id игры.

**Секреты** загружает `deploy`: `APNS_KEY_P8`, `APNS_KEY_ID` — из секретов репозитория;
`TOKEN_KEY` создаётся один раз, если его нет, и никогда не показывается (новый ключ сделал бы все
сохранённые доступы нечитаемыми).

## 10. Игра из каталога: `GET /v1/catalog/stratege`

Поиск во вкладке «Игры» находит игры каталога PlayStation (PSNKit, §PSN в
[domains/psn.md](domains/psn.md)). Связь «игра магазина → список трофеев» (`NPWR`) Sony даёт только
аккаунту, который играл, поэтому для чужой игры телефон спрашивает сервер:

```
GET /v1/catalog/stratege?name=Cult%20of%20the%20Lamb&platform=PS5
→ {"found": true, "game": {"npCommunicationId": "NPWR28536_00", "npServiceName": "trophy2",
   "platform": "PS5", "title": "Cult of the Lamb", "url": "https://stratege.ru/…",
   "owners": 6846, "platinumPercent": 31.2, "averagePlatinumHours": 14,
   "summary": {"difficulty": 4, "hoursMin": 10, "hoursMax": 15, "playthroughs": 1,
               "onlineTrophies": 0, "missableTrophies": 1, "glitchedTrophies": 0,
               "difficultyAffects": false},
   "rarity": [{"id": 0, "rate": 9.8}, …]}}
→ {"found": false}
```

- Без модели и без App Attest (как `GET /v1/guide/{id}`): сервер ищет страницу Stratege по
  названию (`findStrategeGameByName`: два написания названия и название без издания, PS5 и PS4,
  до шести страниц), id списка — тот, что на большинстве картинок трофеев страницы.
- `summary` — сводка из подсказки к платине (как у гайда, без строк), `rarity` — редкость PSN
  каждого трофея по `trophyId` (Sony отдаёт её только игравшему).
- Stratege не ответил (таймаут, 5xx, блок) — `502 source_unavailable`, ничего не кэшируется,
  приложение предлагает повторить.
- Ответ и промах лежат в `GUIDES` (`catalog2:<платформа>:<название>`, 14 и 3 дня); разобранная
  страница — ещё и под ключом гайда (`stratege:<NPWR>`), поэтому гайд по кнопке её не качает.
- Полный гайд чужой игры — обычный `POST /v1/guide` с трофеями, которые телефон взял у PSN.
- **Свои игры** («Что дальше»): тот же запрос с `&id=<NPWR>`. Подходит только страница с этим
  списком в картинках трофеев; страница, которую уже прочёл гайд (`stratege:<NPWR>`), не качается
  снова. Ответ — в `catalog2:id:<NPWR>` (14 и 3 дня). Телефон спрашивает про игры без взятой
  платины, по одной, не больше 20 за синхронизацию, и помнит ответ 14 дней (промах 3 дня):
  `PlatinumEstimateRecord` в кэше. Из оценки — порядок «Быстрые платины» в библиотеке
  (часы × оставшийся прогресс) и `stratege` в `list_games` для совета Плати.

## 11. Оценки игроков: `/v1/ratings`

Насколько сложной была платина (1–5) и сколько часов она заняла, по словам тех, у кого она есть
([решение](decisions/2026-12-30-own-platinum-ratings.md)). Модели нет, страна и `ASSISTANT_ENABLED` не важны.

```
GET    /v1/ratings?ids=NPWR10001_00,NPWR10002_00      до 50 списков, без подписи
→ {"ratings": [{"game": "NPWR10001_00", "count": 2},
               {"game": "NPWR10002_00", "count": 129, "average": 3.6, "levels": [6, 13, 32, 54, 24],
                "hours": {"median": 41, "low": 34, "high": 52}}]}
POST   /v1/ratings       {"voter": "<64 hex>", "votes": [{"game": "NPWR…", "name": "…", "shape": "30-12-4",
                          "difficulty": 4, "hours": 38}]}                → {"ratings": […]}
POST   /v1/ratings/mine  {"voter": "…"}            → {"votes": [{"game", "difficulty", "hours"}]}
DELETE /v1/ratings       {"voter": "…", "game"?: "NPWR…"}   одна оценка или все → {"ok": true}
```

- Всё, кроме `GET`, подписано App Attest, как сборки (§2). Ошибки: 400 `invalid`, 401 `attest`, 429 `limit`,
  503 `ratings_unavailable`.
- **Кто голосует.** `voter` — SHA-256 от номера аккаунта PSN с приставкой (`RatingVoter`): у аккаунта один голос
  за игру с любого телефона, сам номер не уходит. В базе лежит не код, а его HMAC на `TOKEN_KEY` (ключ
  установки так же): без секрета сервера голоса ни к кому не ведут, а с новым `TOKEN_KEY` потеряли бы хозяев. С одной установки голосуют не больше трёх аккаунтов
  (`RATINGS.votersPerKey`). Что платина взята, проверяет приложение, а не сервер.
- **Свои номера игр.** Голос лежит под нашим номером игры (`works`), к нему ведут списки PS5, PS4 и разных
  регионов: сначала по id списка, потом по названию вместе с числом бронзы, серебра и золота основной игры
  (`shape`). Без `shape` по названию не объединяем: ремейк слился бы с оригиналом. Игра, которую сначала встретили под двумя названиями, объединяется, как
  только голос их свяжет. Закроет Sony доступ,
  голоса останутся.
- **Что показываем.** Среднее, разбивка и часы — с пяти голосов (`RATINGS.minVotes`), до этого только их
  число. Часы — медиана и средняя половина (25–75 %).
- **Часы** приложение берёт из времени PlayStation, только если в игру не играли после платины
  (`PlatinumHours`): PSN считает всё время в игре. Сразу после платины PSN ещё не посчитал последнюю сессию:
  голос уходит без часов, они добавятся после синхронизации. Человек может их исправить.
- **Хранение.** Один Durable Object `RatingsBook` с SQLite (`RATINGS`, имя `all`). В нём то, что нельзя собрать
  заново: класс не удалять и не переименовывать. Cloudflare хранит историю базы 30 дней (point-in-time
  recovery).
- На телефоне голос сразу ложится в кэш (`PlatinumRatingRecord`) и уходит сразу или со следующей синхронизацией
  (`RatingsService`). Свои голоса с другого телефона приходят, когда человек открывает десятку или вопрос на экране игры. Цифры игры
  спрашиваются раз в сутки, когда открыт её экран.
