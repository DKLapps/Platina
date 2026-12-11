---
status: done
type: chore
priority: 2
size: s
created: 2026-11-26
updated: 2026-12-11
branch: claude/project-thread-lo1ccp
---
# Прогнать eval Плати

Зачем: качество ответов Плати проверено только вручную.

Готово, когда:
- набор eval прогнан в Actions → Assistant server, результат записан.

Заметки: прогон 2026-12-11 ([run 48783088733](https://github.com/DKLapps/Platina/actions/runs/48783088733)),
13 случаев, effort `low`, промпт и инструменты продакшена:

| Модель | Прошло | Вызовов | Задержка | За случай |
|---|---|---|---|---|
| claude-haiku-5-5 | 12/13 | 3.4 | 6.1 с | $0.0050 |
| claude-sonnet-5-5 | 12/13 | 3.5 | 6.8 с | $0.0259 |

Весь прогон около $0.40 (оценка до запуска: не больше $1.52). У обеих моделей провал один:
`en-web-patch`: искала в вебе, но не дала ссылку на источник. Задача —
[2026-12-11-plati-source-links](../../backlog/2026-12-11-plati-source-links.md).
