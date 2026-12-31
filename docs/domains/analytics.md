# Анонимная статистика (PostHog) и RevenueCat

Сколько людей доходит до главного, возвращаются ли они и где ломается приложение
([решение](../decisions/2026-12-15-posthog.md)). Цифры видны в Warehouse на странице «Бизнес»
(активные, новые, первый запуск пройден, ошибки, удержание) и в самом PostHog, проект «Platina».

## Как устроено

- [`ProductAnalytics`](../../ios/Platina/App/ProductAnalytics.swift) — единственный файл, который
  импортирует PostHog (`posthog-ios`, версия в `ios/project.yml`, та же, что у Tenra).
- Ключ и хост — `PostHogAPIKey` (публичный ключ проекта `phc_…`, он создан для приложений) и
  `PostHogHost` в `Info.plist`. Пустой ключ — статистика выключена.
- Человек — случайный id установки, который делает SDK; `identify()` нет. Без IP (у проекта
  включено «Discard client IP data») и GeoIP, без записи экрана, имён экранов и нажатий. Частые
  нажатия (`$rageclick`) SDK по умолчанию собирает сам, поэтому они выключены в `configure`.
- Выключатель: Настройки › Конфиденциальность › Анонимная статистика (`analytics.enabled`,
  включено по умолчанию). Выключено — `optOut`, ничего не уходит. Отладочная сборка, симулятор и
  демо скриншотов молчат.

## События

Список событий и их свойств — [`ProductEvent`](../../ios/Packages/PlatinaKit/Sources/PlatinaCore/ProductEvent.swift):
и имена, и значения из закрытых списков. Названий игр и трофеев, текста сообщений, PSN ID и токенов
в событиях нет, это держит тест `ProductEventTests`.

| Событие | Когда | Свойства |
|---|---|---|
| `Application Installed`, `Application Opened`, `Application Backgrounded` | SDK сам | |
| `notifications` | ответ на запрос уведомлений | `answer`: `granted`, `denied`, `later` |
| `sign_in_started` | открыт вход в PSN | `method`: `sony`, `npsso` |
| `psn_signed_in` | вход в PSN удался | `method` |
| `library_loaded` | первая синхронизация закончилась, видны игры (раз на установку) | |
| `onboarding_done` | первый запуск пройден: вход есть, библиотека загружена, об уведомлениях спросили (`NotificationQuestion`); раз на установку | |
| `game_opened` | открыт экран игры; возврат с трофея не считается (`countsOpening`) | `platform`: `ps5`, `ps4` |
| `trophy_opened` | открыт трофей | |
| `guide_opened` | открыт гайд, прохождение, глава или «По шагам» | `kind`: `guide`, `walkthrough`, `chapter` |
| `guide_requested`, `guide_ready`, `guide_failed` | сервер Плати собирает, собрал, не собрал | `kind`; у сбоя `reason` (код): `no_answer` — ответ оборвался и повтор не помог, `no_result` — модель ничего не собрала |
| `step_done` | отмечен шаг прохождения | |
| `plati_message` | сообщение Плати | `place`: `general`, `game`; `photo` |
| `plati_answer` | чем кончился ответ | `place`; `result`: `answered` или код (`pro` — кончились бесплатные вопросы) |
| `year_review` | итоги года | `step`: `opened`, `share` |
| `trophy_alerts` | уведомления о трофеях с сервера | `state`: `on`, `off`, `failed` |
| `notification_opened` | нажали на уведомление о трофее | |
| `paywall` | шаг экрана Platina Plus | `paywall_step`, `paywall_source`, `paywall_plan` |
| `pro_purchased` | куплена Platina Plus | `plan`: `monthly`, `annual`; `trial` |
| `session_started` | сессия началась сама: игра запущена на консоли, приложение открыто (`SessionTracker.onStarted`); записи журнала по времени PSN не считаются | |
| `rating_shown` | на экране вопрос о сложности платины (§3.9 [screens.md](screens.md)) или приглашение к десятке | `place`: `moment`, `deck`, `invite`, `game` |
| `rating_given` | платина оценена; изменение оценки не считается | `place`: `moment`, `deck`, `game` |
| `rating_deck_closed` | десятка старых платин закрыта | `rated`: `0`, `1-4`, `5-9`, `10+` |
| `comments_opened` | открыты комментарии игры | |
| `comment_sent` | комментарий отправлен | `reply`: `true` — это ответ |
| `app_error` | ошибка, без текста | `area`: `sign_in`, `session_expired`, `sync`, `plati`, `purchase`; `reason`, тип и код |
| `$exception` | сбой, приходит при следующем запуске ([«Сбои»](#сбои)) | |

- `paywall_step`: `shown` (экран открыт), `ready` (цены на экране), `closed`, `purchase_started`,
  `purchased`, `cancelled`, `pending`, `failed`, `restored`. `paywall_source`: `settings`, `plati`,
  `guide`, `walkthrough`, `chapter`. Имена и шаги те же, что в Tenra.
- С каждым событием идёт `plan`: `free`, `trial`, `pro`, поэтому любой график делится по подписке.
- На `session_started` воронок нет: сессия может уйти из приложения.

Имена `Application Opened`, `Application Installed`, `onboarding_done`, `app_error` — общие для
приложений владельца: по ним Warehouse считает свои цифры. Новое событие — строка в этой таблице,
в `ProductEvent` и в политике (`docs/public/privacy-policy.html`, раздел 6), если оно меняет то,
что уходит с телефона.

## Воронки

Доска [«Platina: воронки и удержание»](https://us.posthog.com/project/806320/dashboard/2554106):

- первый запуск: установка → вход в PSN → библиотека → первая игра, вход по способам;
- игра → гайд → отмеченный шаг, сборка гайда;
- Плати: вопрос → ответ, чем кончаются вопросы;
- Platina Plus: экран → цены → покупка, по тому, что открыло экран;
- удержание по неделям, доля Pro среди открывших, ошибки, уведомления, итоги года.

Переименовал событие или значение — поправь графики доски тем же днём.

## Проверка

Свои запуски молчат: отладочная сборка, симулятор и демо скриншотов событий не шлют
(`ProductAnalytics.isOwnRun`). Чтобы увидеть события, есть Actions → **Analytics check**: приложение
идёт на симуляторе с `-AnalyticsCheck` (первый экран и страница Sony, экраны демо, покупка из
тестового магазина StoreKit), его события помечены `is_check` и `$is_emulator`. После прогона их
видно в PostHog → Activity по `is_check` = `true`.

На графики проверочные события не попадают: тестовый фильтр проекта исключает когорту «Internal /
Test users», а в ней установки из TestFlight и симулятора. Вход в PSN, загрузку библиотеки и
настоящую покупку видно только с телефона (сборка TestFlight, песочница Apple).

## RevenueCat

Пробные периоды, продления, отмены и выручка Platina Plus в графиках RevenueCat
([решение](../decisions/2026-12-24-revenuecat.md)).

- [`SubscriptionReports`](../../ios/Platina/App/SubscriptionReports.swift) — единственный файл,
  который импортирует RevenueCat (`purchases-ios-spm`, версия в `ios/project.yml`).
- RevenueCat только наблюдает (`purchasesAreCompletedBy: .myApp`): покупает и завершает покупки
  приложение (`ProStore`, StoreKit 2), подпись Apple проверяет сервер Плати. RevenueCat недоступен
  или не настроен — Pro покупается, восстанавливается и работает как прежде.
- Подписку, купленную в версии без RevenueCat, SDK находит сам при первом открытии новой версии.
- Человек — случайный id RevenueCat. К нему привязан id установки из PostHog, чтобы события
  подписки попали к тому же человеку. Выключатель статистики на RevenueCat не действует, об этом
  говорит политика (раздел 6a).
- Ключ — `RevenueCatAPIKey` в `Info.plist`, публичный `appl_…`. Пустой — SDK не запускается.
  Секретные ключи RevenueCat (`sk_…`) и ключ `.p8` из App Store Connect в репозиторий не попадают.

### Apple Ads

С 1.3 видно, какая кампания и какое слово поиска в Apple Ads привели к пробному периоду и покупке, как в Tenra.

- При запуске SDK берёт у Apple метку установки (AdServices) и один раз отдаёт её RevenueCat, тот
  спрашивает у Apple, из какой она рекламы. В метке нет сведений о человеке, запрос на отслеживание
  (ATT) не нужен. Метка берётся, только если анонимная статистика включена; в наших прогонах молчит.
- Названия кампаний даёт только связь Advanced в RevenueCat: проект Platina → Integrations → Apple
  AdServices → Advanced → Sign in with Apple, доступ Read Only. Входит владелец.
- Симулятор и TestFlight настоящей метки не дают: работает ли связь, видно по первым установкам из
  рекламы после выпуска, график New Customers с разбивкой по Attribution campaign.

## Сбои

Чтобы `$exception` пришёл и читался, нужны две вещи вне кода:

- **Настройка проекта**: PostHog → проект «Platina» → Settings → Error tracking → «Exception
  autocapture». Пока она выключена, SDK не собирает сбои, что бы ни стояло в
  `errorTrackingConfig.autoCapture`.
- **Символы (dSYM)**: без них в стеке адреса вместо имён функций. Их выгружает последняя фаза
  сборки приложения «PostHog dSYMs» (`ios/project.yml`,
  [`scripts/posthog-upload-dsyms.sh`](../../scripts/posthog-upload-dsyms.sh)), как в Tenra: только в
  Release, через hog (CLI PostHog) и `upload-symbols.sh` из posthog-ios. Сборку она не роняет: нет
  hog, входа или выгрузки — предупреждение, а сводка прогона TestFlight говорит, ушли ли символы.
  Поэтому у приложения `ENABLE_USER_SCRIPT_SANDBOXING: NO`.

Секрета для выгрузки нет: в `testflight.yml` hog ставит `PostHog/setup-hog` (версия закреплена),
а входит он OIDC-токеном GitHub. Для этого в PostHog нужен trusted workload (Settings → Trusted
workloads, добавляет администратор организации): провайдер GitHub Actions, репозиторий
`DKLapps/Platina`, одно условие `event_name` = `workflow_dispatch` (TestFlight запускают вручную,
готовый вариант «Pushes to a branch» не подойдёт), право `error_tracking:write`. Выгруженное видно в
Error tracking → Configuration → Symbol sets.
