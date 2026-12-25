---
status: done
type: chore
priority: 2
size: s
created: 2026-12-23
updated: 2026-12-25
pr: 90
---
# Отчёты о сбоях: чтобы приходили и читались

Зачем: статистика 1.3 обещает сбои. Без настройки проекта PostHog они не приходят, без символов (dSYM)
в стеке адреса вместо имён функций.

Готово, когда:
- [x] в PostHog → проект «Platina» → Settings → Error tracking включён «Exception autocapture»
  (2026-12-25, проверено);
- [x] сборка TestFlight выгружает dSYM, и они видны в Error tracking → Configuration → Symbol sets.

Заметки: код — фаза сборки «PostHog dSYMs» и шаги `testflight.yml`, как в Tenra; что включить и
какой trusted workload добавить, шаг за шагом — [domains/analytics.md](../../domains/analytics.md),
«Сбои». Секрет не нужен. Ушли ли символы, говорит сводка прогона TestFlight. Trusted workload
владелец добавил 2026-12-25, после сборки 55: у неё символов нет, а у сборки 56 они
в PostHog, два набора (приложение и виджеты).
