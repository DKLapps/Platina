# Из чего собрано (DesignKit)


| Где | Компоненты |
|---|---|
| Кнопки, формы, настройки | `DSButton`, `FormSection` + `UniversalRow` |
| Библиотека игр | `CardList`, `ThumbnailCard`, `RemotePhoto`, `ChipPicker`, `UniversalFilterButton`, `.dsSearchSuggestions` |
| Прогресс | `ProgressRing`, `LinearProgressBar`, `ProgressRingTileGrid`, `ProportionBar` (доли типов трофеев) |
| Трофеи | `AchievementMedal`, `AchievementTile`, `AchievementProgressRow`; крупный кубок — `TrophyCupPicture`, полка платин — `PlatinumGrid`, кубки с числами — `CupCounts`: картинки PlayStation, не `TrophyCup` DesignKit; тип и дата получения текстом — `AppColors.readable` / `Status.positiveText` (металлы на серой карточке читались 2,1–3,6:1) |
| Экран игры | `.heroBackground(clearHeight:picture:)` + `.heroScrollEdge(isHeroUnderBar:)`, `ChipPicker` (разделы), `ScoreCard` (сложность), `InfoTip` (откуда цифра) |
| Дорожная карта | `StepTracker`, `ChecklistRow`, `ChecklistSummaryRow` |
| Подсказки и гайды | `ArticleBody`, `ExpandableText`, `StatusBanner` (пропускаемый), `RecommendationBox` |
| Сессия | `RelativeTime(.clock)`, `ChecklistRow`, `.completionMoment`, `.celebration`, `.sparkleBurst` |
| Журнал | `CardList` с `JournalRow` (своё: знает `JournalDay`), `CalendarHeatmap` |
| Статистика | `StatsStrip`, `SegmentedPicker`, `MiniBars` (карточка в профиле) |
| Чат | `ParticleCreature` (через `PlatiCreature`: вещи по дню), `CreatureTabLabel`, `MessageBubble(markdown:)`, `MessageComposer`, `TypingIndicator`, `SuggestionChips`, `ConversationDivider`, `.thinkingShimmer` |
| Гардероб Плати | `PickerCarousel`, `ParticleCreature(accessory:)` |
| Состояния | скелетоны `<Name>Skeleton` + `.skeletonReveal`, `EmptyState`, `MessageBanner` |
| Платина | `MomentOverlay` через `MomentPresenter`, `TrophyCupPicture`, `ShareCardSheet`, `AuroraBackground` |
| Итоги года | `StoryPlayer`, `StoryStage`, `StoryCaption`, `StoryFigure`, `StoryBars` |
| Трофеи в «Статистике» | `BarChart` и `HeroValueChart` в `TrophyChartCard` |
| Platina Plus | `SelectionIndicator` + `.selectionOutline` (варианты), `Grid` на `.cardStyle()` (таблица), `PinnedBar` (своё: закреплённый низ), `StatusBanner` |
| Первый запуск | `ThumbnailRow` + `LinearProgressBar` (пример), `PinnedBar`, `PromptSheet` (вопрос об уведомлениях) |

Чего в DesignKit нет и что, по правилам DesignKit, надо будет добавить туда отдельными PR
(с общими названиями, страницей в Gallery и снапшотами):

- Медаль трофея четырёх типов (бронза, серебро, золото, платина) — скорее всего стиль
  `AchievementMedal`, а не новый компонент.
- Строка счётчиков трофеев по типам (`🏆 1 · 12 · 30 · 48`) — возможно `StatsStrip` со стилем.
- Цвета бронзы, серебра, золота и платины как токены (или палитра в приложении через
  `AppColors.readable` / `pale`).
- Вариант подписки с ценой (`ProPlanCard`), таблица «сейчас и Plus» (`ProComparison`) и низ экрана с
  главной кнопкой (`PinnedBar`): собраны в приложении из токенов DesignKit; пригодятся и Tenra.

Проценты — только через `PercentText` (`ios/Shared`, приложение и виджеты): «55 %» по-русски, «55%»
по-английски. Кнопкам ниже 44 pt зону нажатия расширяет `.tapTarget()`
(`Support/TapTarget.swift`), вид не меняется. Длинное слово под счётчиком (`StatsStrip`) переносится по мягкому
переносу в каталоге строк («слож-ность»), иначе рвётся на последней букве.

Акцент приложения: `DesignKitTheme.accent` = «Плазма» (решение владельца 2026-11-25, вместо
платинового голубого `#3573BA`): `#D6006F` в светлой теме, `#FF4FA0` в тёмной (5,1:1 на белом,
6,9:1 на чёрном), та же пара в `AccentColor` каталога и в виджетах (`PlatinaPalette`); иконка —
тот же кубок на градиенте от тёмной сливы к «Плазме». Индиго
Tenra, зелёный Dalada, малиновый Platina — три приложения различимы с первого взгляда.

Поверхности — серая заливка вместо Liquid Glass (`DesignKitTheme.surface = .fill`, DesignKit
8.12.0, 2026-11-23): карточки и секции серые на белой странице, стекло остаётся у кнопок,
таб-бара и плавающих элементов.

Иконки — Phosphor (`DesignKitTheme.symbols = .phosphor`, DesignKit 8.29.0, план
`docs/plans/2026-12-09-phosphor-rollout.md` DesignKit): ставится в `PlatinaApp.init()` и в
`PlatinaWidgets` (расширение — свой процесс, там же Live Activity); обе цели в `ios/project.yml`
подключают продукт `DesignKitPhosphor` (DesignKit 8.30.0, каталог иконок): без него
`.phosphor` рисует символы Apple. В коде символ называют
по имени Apple, а рисуют через `Image(symbol:)`, `Label(_:symbol:)`, `Tab(_:symbol:value:)`,
`UIImage.symbol(_:)`; DesignKit подставляет пару Phosphor, имя без пары остаётся символом
Apple. `Image(systemName:)` и `systemImage:` у системных вью линт DesignKit отмечает
(`system-symbol`). Иконки App Shortcuts (`systemImageName:`) остаются символами Apple.

## DesignKit в приложении

- Версию двигает workflow **DesignKit update** (`.github/workflows/designkit.yml`), как в Tenra
  и Dalada, а не человек. Раз в сутки (03:41 UTC) и вручную (Actions → DesignKit update) он
  смотрит последний релиз DesignKit (тег `X.Y.Z`, его заметки — GitHub Release тега). Если тот
  новее, workflow меняет `exactVersion` в `ios/project.yml`, проверяет код линтом DesignKit новой
  версии, переносит её строки (`scripts/designkit_strings.py`) и блок DesignKit в `CLAUDE.md`,
  собирает приложение, гоняет тесты PlatinaKit на симуляторе и коммитит «Update DesignKit to
  X.Y.Z» в `main` от `github-actions[bot]`. Красный прогон `main` не трогает: причина — в его
  логе. Версия уже последняя — в сводке прогона «is the latest release». Коммит бота не запускает
  `ios.yml` (коммиты `GITHUB_TOKEN` других workflow не запускают): те же проверки идут в нём
  самом. Новый компонент, которого ещё нет в релизе, — PR в DesignKit; после релиза workflow
  поднимет версию сам (или запусти его вручную).
- Акцент: `DesignKitTheme.accent = PlatinaColors.accent` в `PlatinaApp.init()`, тот же цвет в
  `AccentColor`.
- Поверхности — серая заливка, не стекло: `DesignKitTheme.surface = .fill` там же (DesignKit
  8.12.0, решение владельца 2026-11-23: меньше Liquid Glass). Карточки, секции, чипы, плитки и
  плашки иконок — серые на белой странице; кнопки, таб-бар и поле чата остаются стеклом. Фон
  экранов — `AppColors.Background.page` (белый): на сером фоне карточки
  сольются. Исключение — страница игры: она в цвете обложки (`.pageColour(of:)`,
  [screens.md](screens.md), §3.3); акцент на ней — `.accentOnPage`, фон — `.surfaceBackground`, не
  `AppColors.accent` и не `Background.page`. Своя серая фигура внутри карточки — `AppColors.Background.container` /
  `.containerStrong`, не `Background.card`.
- Второстепенный текст темнее системного серого: `DesignKitTheme.secondaryText = .readable` в приложении
  и в `PlatinaWidgets`, 4,5:1 на белом и на карточке (системный 3,4:1).
- Обновить потягиванием — `.dsRefreshable { … }` (DesignKit 8.21.0): то же замыкание, что у
  `.refreshable`, но над экраном из Dynamic Island вытекает ртуть и становится акцентом. Ставится
  на сам `ScrollView` или `List` (читает его прокрутку), не на `NavigationStack` или контейнер
  вокруг него (`ScrollViewReader` в `GameView`); системный `.refreshable` линт DesignKit
  считает ошибкой.
- Цвета металлов трофеев — `TrophyType.color` в `Support/PlatinaColors.swift` (кандидат в
  токены DesignKit).
- Кубки трофеев — картинки PlayStation (PS5), не символ: `ios/Shared/TrophyCups.xcassets` (в
  приложении и виджетах), имена `PlatinaPalette.cup(_:)`, `hiddenCup` — тёмный кубок скрытого
  трофея. `TrophyType.systemImage` — имя кубка: DesignKit рисует его картинкой везде, где берёт
  символ (`DesignKitSymbols.images`, задаётся в `PlatinaApp` и `PlatinaWidgets`). На экране
  блокировки (виджеты-аксессуары) остаётся символ: там цвет не рисуется. Те же картинки стоят и крупно:
  экран трофея, новая платина, карточка игрока и полка в профиле, итоги года
  ([решение владельца](../decisions/2026-12-24-psn-cups-everywhere.md)). Файлы 192×192, поэтому крупный
  кубок — 132 pt (`TrophyCupPicture.heroSize`): больше он мылит.
- DesignKit не несёт строк: его ключи в `Localizable.xcstrings` пишет
  `scripts/designkit_strings.py` (английский — из Gallery DesignKit, русский — из Dalada и Tenra
  или `RU_OVERRIDES` в скрипте). Workflow запускает его при каждом подъёме версии; ключ без
  русского останавливает подъём — добавь перевод в `RU_OVERRIDES` и запусти workflow снова.
  Вручную: `python3 scripts/designkit_strings.py --designkit <DesignKit> --ru <Dalada>/ios/Dalada/Localizable.xcstrings --ru <Tenra>/Tenra/ru.lproj/Localizable.strings`.
