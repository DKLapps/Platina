# Сервер Плати

Cloudflare Worker между приложением Platina и Claude: хранит ключ Anthropic, проверяет, что
запрос пришёл из настоящего приложения (App Attest), считает квоты, ведёт чат Плати и собирает
гайды по играм (Stratege.ru + веб-поиск). Протокол с приложением — [docs/assistant.md](../../docs/assistant.md).
Содержание переписки сервер не логирует: только коды статусов и ошибок. Журнал запросов
Cloudflare выключен (`invocation_logs` в `wrangler.toml`): в адресах запросов названия игр.

## Что внутри

| Файл | Что делает |
|---|---|
| `src/index.ts` | маршруты, App Attest или `DEV_TOKEN`, квоты, SSE |
| `src/claude.ts` | запрос к модели для чата, события потока → SSE, `done`, ошибки |
| `src/prompt.ts` | характер и правила Плати (`PROMPT_VERSION`) |
| `src/tools.ts` | 20 инструментов на телефоне (5 из них — показа), серверные `web_search` и `web_fetch` |
| `src/builds.ts` | сборщик (Durable Object): гайд, план или глава собираются до конца и без приложения, одна сборка на всех |
| `src/guide.ts` | сборка гайда: вход для модели, `save_guide`, проверка, кэш |
| `src/walkthrough.ts` | прохождение по главам: план, шаги главы, `web_fetch`, проверка, кэш |
| `src/pagemedia.ts` | картинки и видео со страниц гайдов для шагов главы |
| `src/stratege.ts` | поиск и разбор страницы Stratege.ru без модели |
| `src/catalog.ts` | оценка платины со Stratege по названию игры ([docs/assistant.md](../../docs/assistant.md) §10) |
| `src/pro.ts` | Platina Plus: проверка чека Apple, бесплатные лимиты (§2) |
| `src/alerts.ts`, `watcher.ts`, `sony.ts`, `vault.ts`, `apns.ts`, `alerts-text.ts` | уведомления о трофеях: запросы, наблюдатель (Durable Object), вход в PSN, шифрование токенов, пуши, тексты (§9) |
| `src/ratings.ts` | оценки сложности платин от игроков: запросы и все голоса (Durable Object с SQLite), [§11](../../docs/assistant.md) |
| `src/quota.ts`, `src/validate.ts` | квоты в KV, проверка тел запросов |
| `src/appattest.ts`, `cbor.ts`, `der.ts`, `apple-root.ts` | App Attest (как в Tenra) |
| `test/` | юнит-тесты (`npm test`), страницы Stratege в `test/fixtures/` |
| `eval/` | eval на реальном API: синтетический игрок, 13 случаев (ручной запуск) |
| `scripts/smoke-walkthrough.ts` | одна настоящая сборка прохождения (план и глава) с таймингами и ошибками API: Actions → `smoke` |
| `scripts/kv-namespaces.mjs` | создаёт KV-пространства и подставляет их id при деплое |

## Эндпоинты

| Запрос | Что отвечает |
|---|---|
| `GET /v1/health` | `{ok, protocol, prompt, guide_prompt, walkthrough_prompt, alerts}`; `alerts` — можно ли включить уведомления о трофеях |
| `GET /v1/attest/challenge` | `{challenge}`: одноразовый, 5 минут |
| `POST /v1/attest` | регистрирует ключ App Attest: `{keyId, attestation, challenge}` → `{ok, environment}` |
| `POST /v1/turn` | один вызов модели чата, SSE: `text`, `tool`, `search`, `done`, `error` |
| `POST /v1/guide` | гайд из кэша сразу (`guide`) или сборка: `progress` (`stratege`, `search`, `writing`), `guide` или `error` |
| `GET /v1/guide/{npCommunicationId}?language=ru` | гайд из кэша или 404 |
| `POST /v1/walkthrough` | план прохождения (главы) из кэша или сборка: `progress` (`search`, `reading`, `writing`), `walkthrough` или `error` |
| `POST /v1/walkthrough/chapter` | шаги главы (`chapterId`), так же: `chapter` или `error` (`no_walkthrough` — сначала план) |
| `GET /v1/walkthrough/{id}[/chapter/{cid}]?language=ru` | план или шаги из кэша, или 404 |
| `GET /v1/catalog/stratege?name=…&platform=PS5` | оценка платины со Stratege, без модели и без App Attest |
| `POST /v1/alerts`, `DELETE /v1/alerts` | уведомления о трофеях: включить, выключить |
| `PUT /v1/alerts/token` | новый push-токен устройства |
| `GET /v1/ratings?ids=…` | сложность платин по оценкам игроков, без App Attest |
| `POST /v1/ratings`, `POST /v1/ratings/mine`, `DELETE /v1/ratings` | оценить, свои оценки, убрать одну или все |

`/v1/turn`, `POST /v1/guide`, `POST /v1/walkthrough[/chapter]` `/v1/alerts*` и `/v1/ratings` (кроме `GET`) принимают только подписанные App Attest запросы
(`x-platina-key`, `x-platina-assertion`) или, пока задан секрет `DEV_TOKEN`, заголовок
`x-platina-dev: <DEV_TOKEN>` (симулятор). Ошибки до потока: 400 `invalid` (с `reason`),
401 `attest` (с `reason`; `unknown_key` — приложение делает новый ключ), 402 `pro` (бесплатное
кончилось; `reason`: `calls` или `games`), 429 `quota` (`reason`: `monthly`, `daily` или `global`), 451
`region_unavailable`, 503 `disabled`. Без ключа APNs или `TOKEN_KEY` `/v1/alerts*` отвечает 503
`alerts_unavailable`.

## Настройка (`wrangler.toml`, `[vars]`)

| Переменная | По умолчанию | Что это |
|---|---|---|
| `ASSISTANT_ENABLED` | `true` | `false` — все ходы и гайды отвечают 503, модель не вызывается |
| `ASSISTANT_MODEL`, `ASSISTANT_EFFORT` | `claude-haiku-5-5`, `low` | модель чата |
| `GUIDE_MODEL`, `GUIDE_EFFORT` | `claude-sonnet-5-5`, `medium` | модель сборки гайдов |
| `ASSISTANT_MAX_TOKENS`, `GUIDE_MAX_TOKENS` | `16000`, `32000` | предел ответа модели в чате и в сборке |
| `GUIDE_MAX_SEARCHES` | `5` | веб-поисков на вызов модели гайда (`0` — гайд только по Stratege) |
| `WALKTHROUGH_MAX_FETCHES` | `4` | страниц, которые вызов модели прохождения читает `web_fetch` |
| `IMAGE_SOURCES` | `powerpyx.com,psnprofiles.com,stratege.ru,playstationtrophies.org` | сайты, чьи картинки может показать шаг (пусто — ни одной) |
| `WEB_SEARCH_ENABLED`, `WEB_SEARCH_MAX_USES` | `true`, `3` | веб-поиск в чате и его лимит на вызов |
| `MONTHLY_CALLS` | `3000` | вызовов модели на ключ App Attest в месяц |
| `PRO_ENABLED` | `true` | `false` снимает бесплатные лимиты со всех |
| `FREE_MONTHLY_CALLS`, `FREE_GAMES` | `60`, `1` | бесплатно: вызовов чата в месяц и игр со сборкой на установку; те же числа в `ProLimits` приложения |
| `PRO_PRODUCTS`, `PRO_DEVICES` | обе подписки, `10` | продукты Platina Plus и сколько установок открывает одна подписка |
| `DAILY_GUIDES` | `20` | сборок гайда, плана или главы на ключ в день (из кэша бесплатно) |
| `GLOBAL_DAILY_CALLS` | `3000` | всех вызовов за день — предохранитель трат |
| `GUIDE_CALL_WEIGHT` | `50` | сколько вызовов в `GLOBAL_DAILY_CALLS` весит одна сборка гайда |
| `BLOCKED_COUNTRIES` | `RU,BY` | страны, где Anthropic не работает → 451 |
| `APP_ID` | `SY2L2VMQP7.dakacom.Platina` | Team ID + bundle id для App Attest |

Секреты (не в файлах): `ANTHROPIC_API_KEY`, необязательный `DEV_TOKEN`; для уведомлений о трофеях —
`APNS_KEY_P8` и `APNS_KEY_ID` (ключ APNs) и `TOKEN_KEY` (деплой создаёт его сам, один раз); для жалоб на
комментарии — `MODERATORS`. KV: `ATTEST`
(ключи App Attest), `QUOTA` (счётчики, установки подписок, бесплатные игры), `GUIDES` (гайды, планы и главы прохождений на 30 дней, разобранный
Stratege на 14 дней).

Новая модель или лимит — правка `wrangler.toml` и деплой. Изменение промпта — новый
`PROMPT_VERSION` и прогон eval до деплоя.

## Первый запуск (один раз)

1. **Cloudflare.** Аккаунт на [dash.cloudflare.com](https://dash.cloudflare.com) и план
   Workers Paid ($5 в месяц): на бесплатном у запроса 10 мс процессора и 1 000 записей в KV
   в день, сборке гайда этого мало. В Workers & Pages один раз выберите поддомен
   `*.workers.dev`.
2. **Токен Cloudflare.** My Profile → API Tokens → Create Token → шаблон «Edit Cloudflare
   Workers» (в нём есть Workers Scripts и Workers KV Storage) → ваш аккаунт → Create. Account
   ID — на странице Workers & Pages справа.
3. **Ключ Anthropic.** [console.anthropic.com](https://console.anthropic.com) → Settings →
   Workspaces: отдельное пространство «Platina» с лимитом трат в месяц (например, $30) →
   API key в нём. Для eval — второе пространство «Platina eval» со своим лимитом и своим ключом.
4. **Секреты репозитория.** GitHub → Settings → Secrets and variables → Actions → New
   repository secret:
   - `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID` — из шага 2;
   - `ANTHROPIC_API_KEY` — ключ «Platina»;
   - `PLATINA_DEV_TOKEN` — по желанию, для симулятора: длинная случайная строка
     (`openssl rand -hex 24`); тот же токен — в Debug-конфигурацию приложения
     (`PlatinaAssistantDevToken` в Info.plist через xcconfig). Без него симулятор к серверу
     не пройдёт, а деплой удалит старый `DEV_TOKEN` с Worker'а;
   - `APNS_KEY_P8` (текст файла `.p8` целиком), `APNS_KEY_ID` — ключ APNs из аккаунта разработчика
     Apple; без них нет уведомлений о трофеях;
   - `PLATINA_MODERATORS` — PSN ID тех, кто решает жалобы на комментарии, через запятую (docs/assistant.md §12);
   - `ANTHROPIC_EVAL_API_KEY` — по желанию, ключ «Platina eval».
5. **KV-пространства.** Actions → Assistant server → Run workflow → action `setup`. Он
   создаст `platina-assistant-attest`, `-quota`, `-guides` (если их нет) и напечатает их id.
   Вписывать их в `wrangler.toml` не обязательно: деплой находит их по имени сам. Если
   хочется видеть их в файле — замените ими `REPLACE_WITH_..._NAMESPACE_ID` и закоммитьте.
   (Без Actions: `npx wrangler kv namespace create platina-assistant-attest` и т. д.)
6. **Деплой.** Run workflow → action `deploy`. Он прогонит тесты, задеплоит Worker,
   загрузит секреты и напишет в Summary адрес вида
   `https://platina-assistant.<поддомен>.workers.dev`; проверка — `<адрес>/v1/health`.
7. **Адрес в приложение.** В `ios/Config/Local.xcconfig` (файл не в git; можно и в
   `ios/Config/Platina.xcconfig`) — только хост, без `https://` (`//` в xcconfig начинает
   комментарий):
   ```
   PLATINA_ASSISTANT_HOST = platina-assistant.<поддомен>.workers.dev
   ```
   Для симулятора там же `PLATINA_ASSISTANT_DEV_TOKEN = <значение PLATINA_DEV_TOKEN>` (в
   Release-сборку он не попадает). Пустой хост — вкладка Плати объясняет, что сервер не
   настроен. Для TestFlight из Actions хост берётся из переменной репозитория
   `PLATINA_ASSISTANT_HOST` (docs/testflight.md).

Дальше любой деплой — тот же action `deploy`. Он перезапускает Durable Objects: сборка, которая шла в
эту минуту, начнётся заново. Класс и миграцию Durable Object из `wrangler.toml` не убирают, даже когда
откатывают код. Выключить Плати без релиза —
`ASSISTANT_ENABLED = "false"` и деплой.

## Разработка

```bash
cd server/assistant
npm ci
npm run typecheck && npm test
npx wrangler dev          # локально; секреты — в .dev.vars (не в git)
```

Eval (тратит кредиты, только вручную): `ANTHROPIC_API_KEY=<ключ eval> npm run eval -- --models
claude-haiku-5-5 --effort low --yes` или Actions → action `eval`. Без `--yes` печатает только
оценку стоимости. Отчёт — `eval/out/<время>/summary.md`.

Action `probe` показывает, что `web_fetch` отдаёт со страницы гайда: текст, адреса картинок, id видео
YouTube (два вызова модели).

## Стоимость

Цены Anthropic за 1M токенов: Haiku 5.5 $0.10 / $0.50, Sonnet 5.5 $2 / $10; веб-поиск $0.01
за запрос.

- **Чат**: вызов на Haiku — около $0.001–0.003 (промпт и инструменты кэшируются), вопрос — 2–4
  вызова, плюс $0.01 за каждый веб-поиск. 60 вопросов в месяц — порядка $0.2–0.5.
- **Гайд**: сборка на Sonnet с 3–5 поисками — около $0.10–0.25, один раз на игру и язык;
  потом 30 дней из кэша бесплатно. Stratege читается одной страницей на игру и тоже кэшируется.
- Приложение ушло посреди сборки — она всё равно оплачена один раз: доходит до конца и ложится в
  кэш. Сборщик на Cloudflare — доли цента за сборку.
- **Cloudflare**: Workers Paid $5 в месяц покрывает такой трафик с запасом.
- Жёсткий предел — лимит трат пространства в консоли Anthropic; `GLOBAL_DAILY_CALLS` гасит
  всплеск за день раньше, чем лимит выключит Плати до конца месяца.
- Eval: все случаи на Haiku — несколько центов, на Sonnet — до доллара.
