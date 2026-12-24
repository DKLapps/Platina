# Анонимная статистика (PostHog)

Сколько людей доходит до главного, возвращаются ли они и где ломается приложение
([решение](../decisions/2026-12-15-posthog.md)). Цифры видны в Warehouse на странице «Бизнес»
(активные, новые, знакомство пройдено, ошибки, удержание) и в самом PostHog, проект «Platina».

## Как устроено

- [`ProductAnalytics`](../../ios/Platina/App/ProductAnalytics.swift) — единственный файл, который
  импортирует PostHog (`posthog-ios`, версия в `ios/project.yml`, та же, что у Tenra).
- Ключ и хост — `PostHogAPIKey` (публичный ключ проекта `phc_…`, он создан для приложений) и
  `PostHogHost` в `Info.plist`. Пустой ключ — статистика выключена.
- Человек — случайный id установки, который делает SDK; `identify()` нет. Без IP (у проекта
  включено «Discard client IP data») и GeoIP, без записи экрана, имён экранов и нажатий.
- Выключатель: Настройки › Конфиденциальность › Анонимная статистика (`analytics.enabled`,
  включено по умолчанию). Выключено — `optOut`, ничего не уходит. В демо скриншотов молчит.

## События

| Событие | Когда |
|---|---|
| `Application Installed`, `Application Opened`, `Application Backgrounded` | SDK сам |
| `onboarding_done` | первый запуск пройден: вход есть, первая библиотека загружена, об уведомлениях спросили (`NotificationQuestion`); один раз на установку, после `psn_signed_in` |
| `psn_signed_in` | вход в PSN (`AppModel.signIn`) |
| `session_started` | сессия началась сама: игра запущена на консоли, приложение открыто (`SessionTracker.onStarted`); записи журнала по времени PSN не считаются |
| `plati_message` | сообщение Плати (`ChatView`) |
| `app_error` | `area`: `sign_in`, `session_expired`, `plati`; тип и код ошибки, без текста |
| `$exception` | сбой, приходит при следующем запуске ([«Сбои»](#сбои)) |

Имена `Application Opened`, `Application Installed`, `onboarding_done`, `app_error` — общие для
приложений владельца: по ним Warehouse считает свои цифры. Новое событие — строка в этой таблице,
в `ProductEvent` и в политике (`docs/public/privacy-policy.html`, раздел 6), если оно меняет то,
что уходит с телефона.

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
