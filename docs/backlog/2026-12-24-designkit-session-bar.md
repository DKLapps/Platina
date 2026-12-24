---
status: ready
type: bug
priority: 3
size: s
created: 2026-12-24
updated: 2026-12-24
---
# DesignKit: полоса сессии и слайды историй

Зачем: в Platina две вещи обойдены снаружи, потому что исправить их можно только в DesignKit.

Готово, когда:
- `LiveSessionBar` сам держит одну строку, а часы не обрезаются ни на одном размере шрифта: у часов
  `.lineLimit(1).fixedSize()`, у `detail` `.lineLimit(1)`, на размерах универсального доступа `detail`
  уходит;
- `StorySlide` сам держит контраст текста на ярком фоне (затемнение между `AuroraBackground` и
  текстом);
- в Platina убраны `.lineLimit(1)` и `.dynamicTypeSize` у полосы (`RootView`) и `PlatinaColors.story`.

Заметки: на xxxLarge часы «1:24:09» целы, от десяти часов на узком телефоне не проверено; `StorySlide` кладёт белый и
полупрозрачный текст прямо на `AuroraBackground(intensity: 1)`.
