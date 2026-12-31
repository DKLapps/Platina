# Архитектура приложения


```
ios/
├── project.yml                 XcodeGen; Platina.xcodeproj генерируется и не хранится в git
├── Config/Platina.xcconfig     хост сервера Плати; локальные значения — Config/Local.xcconfig (не в git)
├── Platina/                    приложение
│   ├── App/                    точка входа, AppModel (сессия PSN, синхронизация, сессии, Плати),
│   │                           RootView и вкладки, фоновое обновление, Siri (StepShortcuts,
│   │                           фразы — AppShortcuts.xcstrings), Spotlight (`SpotlightIndex`:
│   │                           игры и трофеи в поиске iPhone, переход в игру или трофей)
│   ├── Features/<Экран>/       Path, Library, Catalog (поиск в PlayStation Store, карточка
│   │                           чужой игры), Game (+ гайд), Walkthrough (прохождение по главам),
│   │                           Trophy, Session, Journal (журнал по дням), Plati, Rating (сложность
│   │                           платины по оценкам игроков), Pro (Platina
│   │                           Plus), Profile, Friends, YearInReview, Settings (шестерёнка в
│   │                           профиле: аккаунт, спойлеры), SignIn, Onboarding, Share, Widgets
│   ├── Support/                цвета приложения, тексты, кэш картинок (`PhotoCache`)
│   ├── Localizable.xcstrings   строки: русский (основной) и английский, плюс ключи DesignKit
│   └── Platina.entitlements    App Group (виджеты), iCloud (данные человека), пуши CloudKit
├── PlatinaWidgets/             расширение: Live Activity сессии (с шагом и ✓), виджеты «Путь к
│                               платине», «Последний трофей», «Следующий шаг» (экран блокировки,
│                               с ✓), кнопка «Что дальше» в Пункте управления (читают снимок из App
│                               Group); свой `Localizable.xcstrings` для имени кнопки
├── Shared/                     в обоих таргетах: `CompleteStepIntent` — ✓ на Live Activity и
│                               виджете (LiveActivityIntent выполняется в приложении),
│                               `StartSessionIntent` — кнопка «Что дальше» (открывает приложение);
│                               `TrophyCups.xcassets` — кубки трофеев, `PercentText` — проценты
└── Packages/PlatinaKit/
    ├── PSNKit                  единственная дверь в PSN: вход, токены (Keychain), клиент, модели,
    │                           Game Help (без UI)
    ├── PlatinaCore             логика без UI и SwiftData: план синхронизации, время в играх,
    │                           статистика, фильтры библиотеки
    ├── PlatinaAssistant        клиент Плати: протокол, цикл разговора, сервер, App Attest, гайд,
    │                           прохождение (модели, где человек — `WalkthroughPosition`)
    ├── PlatinaShared           общее с расширением: атрибуты Live Activity, снимок виджетов
    └── PlatinaStore            SwiftData (кэш PSN + данные человека), LibrarySync,
                                FriendsSync, PlatinumEstimateService, RatingsService,
                                SessionTracker, AssistantService, GuideService,
                                WalkthroughService, AssistantToolkit, GameHelpService
                                (только Apple; на Linux файлы в `#if canImport(SwiftData)`)
server/assistant/               сервер Плати: Cloudflare Worker (TypeScript, @anthropic-ai/sdk;
                                docs/assistant.md)
scripts/designkit_strings.py    ключи строк DesignKit → каталог приложения
scripts/setup.sh                один раз на Mac: XcodeGen, git-хуки, проект
scripts/xcodegen-if-needed.sh   из .githooks: проект заново после pull, если изменился project.yml
                                или список файлов (проект не в git)
scripts/check-xcode-project.sh  фаза сборки обеих целей: старый проект (другая версия DesignKit,
                                нет новых файлов) останавливает сборку с тем, что запустить
```

PSNKit, PlatinaCore, PlatinaAssistant и PlatinaShared тестируются и на Linux (`swift test`);
PlatinaStore — на симуляторе в CI.

- **Swift 6**, iOS 26+, DesignKit по точной версии; workflow «DesignKit update» поднимает
  версию, как в Tenra и Dalada. Сборка — Xcode 27 (iOS 27 SDK).
- **iPhone, iPad и Mac** (этап 10): на Mac идёт приложение для iPad. Логика живёт в пакете без
  UIKit, экраны — SwiftUI без проверок «это iPhone» и без жёстких размеров экрана; то, что есть
  только на iPhone (Live Activity, Dynamic Island, App Attest на Mac), — за проверкой доступности.
- **Хранение**: SwiftData. Данные PSN можно скачать заново; свои данные (сессии, заметки,
  цели, чаты, статусы игр) синхронизируются через iCloud (CloudKit).
- **Синхронизация**: `trophyTitles` сортируется по времени изменения, так что трофеи качаем
  только для изменившихся игр. Повторы с паузами при ошибках и лимитах. Фоновое обновление
  (`BGAppRefreshTask`) раз в несколько часов, локальное уведомление о новых трофеях; если
  включены уведомления о трофеях с сервера (1.1), локальные не шлются.
- **Запись**: экраны читают через `@Query`; пишет только `LibraryStore` (главный контекст,
  [решение](decisions/2026-12-03-sync-main-context.md)).
- **Бюджет синхронизации** (`LibrarySync`): каждая синхронизация — профиль и список игр (3
  запроса), трофеи только изменившихся игр в пределах бюджета (`SyncPlanner.defaultRequestBudget`),
  время в играх. Сама — не чаще раза в 10 минут, если не ждут игры; открытая игра догружается
  сразу (`refreshGame`).
- **Безопасность**: токены Sony только в Keychain, на наш сервер не уходят. Уведомления о
  трофеях получают у Sony свой код для сервера (docs/assistant.md §9).
- **Локализация**: String Catalog, русский (основной) и английский с первого дня.
- **Тесты**: `PSNKit` и синхронизация на сохранённых JSON-ответах (swift-testing).
- **Сборка**: этот контейнер на Linux, SwiftUI здесь не компилируется. Компилятор — CI на macOS
  (GitHub Actions), как у DesignKit: пушим, читаем логи. TestFlight-сборка из CI.

## Модель данных

Записи SwiftData — `ios/Packages/PlatinaKit/Sources/PlatinaStore`; два хранилища в одном
`ModelContainer` (`LibraryStore.makeContainer`).

| Хранилище | Записи |
|---|---|
| Кэш (`cacheModels`, пересобирается синхронизацией) | `GameRecord` (игра, платформа, арт, счётчики, время), `TrophyRecord`, `TrophyGroupRecord`, `ProfileRecord`, `TitleLinkRecord` (игра → список трофеев), `GuideRecord` (гайд Плати), `WalkthroughRecord` и `ChapterRecord` (план и главы прохождения), `FriendRecord` и `FriendTitleRecord` (друзья и их прогресс), `PlatinumEstimateRecord` (оценка платины Stratege), `PlatinumRatingRecord` (своя оценка сложности и что говорят другие; отправленная возвращается с сервера) |
| Данные человека (`userModels`, iCloud) | `GamePlanRecord` (статус игры, цели), `PlaySessionRecord`, `NoteRecord`, `ConversationRecord` (разговоры с Плати), `WalkthroughProgressRecord` (где человек в прохождении), `WishlistRecord` (игра магазина в «Хочу платину»: сама игра JSON и оценка Stratege) |

Кэш, который новая версия не может открыть, создаётся заново. Данные человека не удаляются никогда
и готовы к CloudKit: у всех полей значения по умолчанию, нет `.unique`, на игры ссылаются по id. Новая запись или поле здесь — схему CloudKit снова выкатить в продакшен
([testflight.md](testflight.md)); все шаги смены схемы — навык
[schema-change](../.claude/skills/schema-change/SKILL.md).
