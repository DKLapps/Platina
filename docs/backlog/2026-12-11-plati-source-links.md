---
status: in-progress
type: bug
priority: 2
size: s
created: 2026-12-11
updated: 2026-12-11
branch: claude/project-thread-lo1ccp
---
# Плати не ссылается на источник после поиска в вебе

Зачем: промпт требует ссылку Markdown на страницу из поиска, но в eval (`en-web-patch`) ни Haiku,
ни Sonnet её не дали. Приложение не показывает citations веб-поиска, так что человек не видит,
откуда совет.

Готово, когда:
- `en-web-patch` проходит у Haiku и Sonnet в eval (Actions → Assistant server → `eval`, cases
  `en-web-patch`);
- остальные случаи eval не упали.

Заметки: варианты: сделать правило в `src/prompt.ts` жёстче (новый `PROMPT_VERSION`), или сервер
сам дописывает ссылки из `citations` блоков текста. Прогон одного случая на двух моделях стоит
около $0.03. Транскрипты прогона 2026-12-11 — артефакт `assistant-eval` run 48783088733.
