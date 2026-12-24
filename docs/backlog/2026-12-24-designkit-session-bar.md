---
status: ready
type: bug
priority: 3
size: s
created: 2026-12-24
updated: 2026-12-24
---
# DesignKit: слайды историй

Зачем: контраст текста слайдов в Platina обойдён снаружи, потому что исправить его можно только в
DesignKit.

Готово, когда:
- `StorySlide` сам держит контраст текста на ярком фоне (затемнение между `AuroraBackground` и
  текстом);
- в Platina убран `PlatinaColors.story`.

Заметки: полосы сессии (`LiveSessionBar`) в Platina больше нет; `StorySlide` кладёт белый и полупрозрачный текст прямо на `AuroraBackground(intensity: 1)`.
