# Архитектура приложения


```
Platina/
├── ios/
│   ├── project.yml            XcodeGen (проект генерируется, .xcodeproj не в git)
│   ├── Platina/               приложение: экраны, навигация
│   ├── PlatinaWidgets/        Live Activity, виджеты, кнопка Пункта управления
│   └── Packages/PlatinaKit/   SPM-пакет
│       ├── PSNKit             вход, токены, клиент API, DTO, Game Help (без UI)
│       ├── PlatinaCore        логика без UI и SwiftData: план синхронизации, время, статистика
│       ├── PlatinaStore       SwiftData, синхронизация, сессии, Плати на телефоне, Game Help
│       ├── PlatinaAssistant   клиент сервера, цикл инструментов, App Attest
│       └── PlatinaShared      общее с расширением: Live Activity, снимок виджетов
├── server/assistant/          Cloudflare Worker (TypeScript, @anthropic-ai/sdk)
└── docs/
```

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
| Кэш (`cacheModels`, пересобирается синхронизацией) | `GameRecord` (игра, платформа, арт, счётчики, время), `TrophyRecord`, `TrophyGroupRecord`, `ProfileRecord`, `TitleLinkRecord` (игра → список трофеев), `GuideRecord` (гайд Плати), `WalkthroughRecord` и `ChapterRecord` (план и главы прохождения), `FriendRecord` и `FriendTitleRecord` (друзья и их прогресс), `PlatinumEstimateRecord` (оценка платины Stratege) |
| Данные человека (`userModels`, iCloud) | `GamePlanRecord` (статус игры, цели), `PlaySessionRecord`, `NoteRecord`, `ConversationRecord` (разговоры с Плати), `WalkthroughProgressRecord` (где человек в прохождении), `WishlistRecord` (игра магазина в «Хочу платину»: сама игра JSON и оценка Stratege) |

Данные человека готовы к CloudKit: у всех полей значения по умолчанию, нет `.unique`, на игры
ссылаются по id. Новая запись или поле здесь — схему CloudKit снова выкатить в продакшен
([testflight.md](testflight.md)); все шаги смены схемы — навык
[schema-change](../.claude/skills/schema-change/SKILL.md).
