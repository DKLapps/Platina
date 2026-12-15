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
| `onboarding_done` | пройдена последняя страница знакомства (`RootView`) |
| `psn_signed_in` | вход в PSN (`AppModel.signIn`) |
| `session_started` | начата сессия (`AppModel.startSession`) |
| `plati_message` | сообщение Плати (`ChatView`) |
| `app_error` | `area`: `sign_in`, `session_expired`, `plati`; тип и код ошибки, без текста |
| `$exception` | сбой, приходит при следующем запуске |

Имена `Application Opened`, `Application Installed`, `onboarding_done`, `app_error` — общие для
приложений владельца: по ним Warehouse считает свои цифры. Новое событие — строка в этой таблице,
в `ProductEvent` и в политике (`docs/public/privacy-policy.html`, раздел 6), если оно меняет то,
что уходит с телефона.
