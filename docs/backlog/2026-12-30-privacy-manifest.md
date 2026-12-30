---
status: ready
type: chore
priority: 2
size: s
created: 2026-12-30
updated: 2026-12-30
---
# Добавить манифест приватности

Зачем: Apple просит в `PrivacyInfo.xcprivacy` причину для `UserDefaults` и дат файлов. Приложение пользуется и тем и
другим, а файла в нём нет.

Готово, когда:
- `ios/Platina/PrivacyInfo.xcprivacy` попадает в приложение и называет причины: `UserDefaults` (`CA92.1`), даты
  файлов своей папки в `PhotoCache` (`C617.1`);
- виджеты проверены: пользуются такими API сами, есть и у них свой файл;
- собираемые данные в нём те же, что в [app-store.md](../app-store.md) §2, `NSPrivacyTracking` выключен;
- сборка TestFlight загружена без писем Apple об `ITMS-91053`.

Заметки: для версии после 1.3: сборки 38, 43 и 67 Apple приняла и без файла. Образец — `Tenra/PrivacyInfo.xcprivacy` в
репозитории Tenra. Коды причин сверить с документацией Apple («Describing use of required reason API»).
