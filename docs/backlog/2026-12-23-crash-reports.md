---
status: blocked
type: chore
priority: 2
size: s
created: 2026-12-23
updated: 2026-12-23
needs-owner: "в PostHog у проекта Platina включить Exception autocapture и добавить trusted workload для DKLapps/Platina"
---
# Отчёты о сбоях: чтобы приходили и читались

Зачем: статистика 1.3 обещает сбои, но у проекта PostHog «Platina» не включён «Exception
autocapture» (проверено 2026-12-23, у Tenra включён). По заметкам Tenra, SDK выключает сбор сбоев,
когда настройка проекта выключена, что бы ни стояло в коде: сбои не придут совсем. И сборка не выгружает символы (dSYM),
поэтому стек был бы из адресов без имён функций. В Tenra решено и то и другое.

Готово, когда:
- в PostHog → проект «Platina» → Settings → Error tracking включён «Exception autocapture»;
- сборка TestFlight выгружает dSYM, и они видны в Error tracking → Configuration → Symbol sets.

Заметки: как у Tenra — `docs/domains/analytics.md` её репозитория, §PostHog
(`scripts/posthog-upload-dsyms.sh`, шаг `PostHog/setup-hog` в `testflight.yml`). Ключ в секретах
не нужен: hog входит OIDC-токеном GitHub. Trusted workload (Settings → Trusted workloads,
добавляет администратор организации): провайдер GitHub Actions, репозиторий `DKLapps/Platina`,
одно условие `event_name` = `workflow_dispatch`, право `error_tracking:write`. Лучше до выхода
1.3: у уже выпущенной сборки dSYM не появятся.
