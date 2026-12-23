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
когда настройка проекта выключена, что бы ни стояло в коде: сбои не придут совсем. Выгрузка символов
(dSYM) в сборке есть, но PostHog ещё не доверяет репозиторию: без неё стек будет из адресов без имён
функций.

Готово, когда:
- в PostHog → проект «Platina» → Settings → Error tracking включён «Exception autocapture»;
- сборка TestFlight выгружает dSYM, и они видны в Error tracking → Configuration → Symbol sets.

Заметки: код — фаза сборки «PostHog dSYMs» и шаги `testflight.yml`, как в Tenra; что включить и
какой trusted workload добавить, шаг за шагом — [domains/analytics.md](../domains/analytics.md),
«Сбои». Секрет не нужен. Ушли ли символы, говорит сводка прогона TestFlight. Лучше до выхода 1.3: у
уже выпущенной сборки символы сами не появятся.
