# Свои тренировки и прогресс iOS

Перенесена логика Android для своих формул, игр, статистики и графиков.

- «Сохранить» заменяет облачный набор формул и игр полным набором устройства. «Восстановить» выбирает полный облачный набор. Отсутствие расширения в старой копии сохраняет локальные формулы; присутствующее пустое расширение означает пустой набор.
- Автоматическая синхронизация сравнивает оба набора с последним подтверждённым снимком. Изменения одного устройства применяются автоматически; независимые изменения двух устройств требуют выбора целого набора. Удаления сохраняют UUID, чтобы старая копия не вернула удалённые формулы.
- Серверный слушатель ревизии `backups/current` сообщает об изменениях другого устройства. Списки тренировок обновляются; редактор и активная игра защищены от применения облачной копии. При уходе в фон/выходе из аккаунта слушатель отключается.
- Данные разделены по владельцу. Существующий `CustomTraining/content.json` сохраняется, гостевые данные переносятся при первом присоединении профиля. UUID Android из 32 и 36 символов сохраняют исходное облачное представление.
- Каждый правильный ответ увеличивает общий и дневной счётчик. Локальная очередь и квитанции операции защищают от повторного учёта после перезапуска; проверка владельца и поколения прогресса защищает после сброса.
- Статистика формул/выражений отображается в общих разделах. Подпись формулы: «Название · формула»; совпадающие подписи показываются один раз. Служебный хеш остаётся внутренним идентификатором.
- Полный сброс удаляет статистику, результаты, рекорды и графики своих игр; определения формул и настройки игр сохраняются. Без облачной галочки действует локальный сброс с паузой автосинхронизации, с галочкой очищенный снимок отправляется в облако. Отметки очистки защищают от возврата старых результатов. Очистка отдельной игры передаётся даже при пустой локальной истории.
- Нативный файл iOS и переносимый файл Android v6 включают свои тренировки. Ранее поддерживаемые Android v5 и старые нативные копии продолжают читаться. Аккаунты, покупки и незавершённые свои игры не передаются в переносимой секции.

## Файлы и методы

- `AppConstants.swift`: `ENABLE_PREMIUM_SIMULATION = false`; `simulatePro` использует этот флаг для существующих проверок Premium.
- `Training/TrainingCloudContent.swift` (новый): `validate/decode/encoded`, `uuid/formulaKey/rowKey`, `merge/replacingDefinitions/sameDefinitions/withoutStatistics` — формат Android, версии формул, объединение статистики и полный выбор структуры.
- `Training/TrainingStore.swift`: `snapshot/apply/switchOwner`, `change/save/record`, `recordAttempt/flushPending`, `clearStatistics/clearGameStatistics` — атомарные локальные файлы, профили, очередь ответов и отметки удаления.
- `Training/TrainingSession.swift`: `install`, `saved/save/storageKey` — идентичность текущего примера и сохранение активной игры по владельцу.
- `Training/CustomGameViewController.swift`: `init/generate/act/finish` — сохранение попыток, увеличение счётчиков, продолжение прежней локальной игры.
- `Training/TrainingViewController.swift`: `buildContent` — обновление списка после облачного изменения. `TrainingStatisticsViewController.swift`: `buildContent` — явная синхронизируемая очистка истории игры.
- `Training/TrainingFormula.swift`, `Resources/en.lproj/Training.strings`, `Resources/ru.lproj/Training.strings`: английский резервный текст, сравнение числа формул/игр и пояснение конфликта.
- `Archives/ProgressArchive.swift`: `init/decode/validate`; `AndroidProgressArchive.swift`: `validate/nativeArchive`; `AndroidArchiveExport.swift`: `androidEncoded` — необязательное расширение iOS, импорт v5/v6, экспорт v6.
- `Data/AppDataStore.swift`: `prepare/exportProgressArchive/importProgressArchive/mergeCloudProgress`, `applyCustomAnswer/practiceStatistics/resetLocalProgress/clearPracticeStatistics` — связь своего хранилища с основным прогрессом.
- `Data/ProgressRepository.swift`: `applyCustomAnswer/importProgressArchive/resetLocalProgress` — проверка поколения и владельца, отсутствие дублирования переносимой секции в SQLite, отметка полного сброса.
- `Cloud/CloudProgress.swift`: `isEmpty/validate`; `CloudProgressArchive.swift`: `init/archive`; `CloudProgressMerge.swift`: `merge` — включение своего набора в снимки и учёт сброса при объединении.
- `Cloud/CloudFirestore.swift`: `CloudPayload.init`, `watch/read/decode/write` — сжатие и атомарная запись дополнительного документа вместе с `current`.
- `Cloud/CloudSync.swift`: `activate/watchRemote/selectProfile/synchronize/deleteAccount` — слушатель, защита изменившейся локальной версии, направление сохранения/восстановления, конфликты и очистка.
- `Cloud/CloudViewController.swift`: `refreshUsage/update` — учёт своих данных и сравнение наборов. `Shell/AppRootViewController.swift`: `startServices` — синхронизация на экране списка тренировок.
- `Statistics/ImportedPracticeRecord.swift`: `isTrickRecord/practiceRecords`; `PracticeStatistics.swift`: дополняемые агрегаты; `StatisticsViewController.swift`: `updateSelections/rebuild/trickName` — общие экраны для встроенных трюков и своих формул.
- `docs/PREMIUM_TRAINING_SETUP_RU.md`: актуализированы облако, файлы и флаг Premium.

## Firebase и проверка

Используется уже введённый Android путь `users/{uid}/backups/custom_training`: `schemaVersion`, `revision`, `updatedAt`, `encoding`, `data`, `resetAt`. Внутри шесть прежних секций: `examples`, `games`, `results`, `formulaStats`, `formulaGroups`, `exampleStats`. Прежние документы прогресса не меняли формат. Повторно менять правила не требуется, если путь `custom_training` уже опубликован с `validStatistics(uid, true, true)`.

Проверка: `xcodebuild`, Debug, generic iOS Simulator, без подписи — **BUILD SUCCEEDED**. Лог: `/tmp/math_ios_progress_build.log`. Тесты, установка и запуск не выполнялись. Восстановление после переустановки и одновременная работа двух устройств требуют ручной проверки пользователем.

Изменён современный **iOS Math_Tricks**. В этой задаче **Android Math_Tricks**, **ios-legacy**, **AppStoreScreenshots** не менялись. Предшествующие правки экранов решений/результатов, покупок, ресурсов и Android сохранены.
