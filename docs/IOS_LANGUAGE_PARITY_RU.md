# Языки Android и RTL в iOS

Изменён современный проект `ios/Math_Tricks`. Проекты `android/Math_Tricks`, `ios-legacy` и `AppStoreScreenshots` не менялись. Изменения, существовавшие до задачи, сохранены.

## Языки

Добавлены 12 языков Android: азербайджанский (`az`), чешский (`cs`), филиппинский (`fil`, папка Android `values-b+fil`), гуджарати (`gu`), хинди (`hi`), маратхи (`mr`), малайский (`ms`), нидерландский (`nl`), шведский (`sv`), тамильский (`ta`), телугу (`te`), урду (`ur`). Всего в iOS теперь 38 локалей, включая английскую.

В каждой новой папке `Math_Tricks/Resources/<язык>.lproj` добавлены:

- `Catalog.strings`: названия, правила и формулы трюков.
- `Steps.strings`: описания шагов и названия разрядов.
- `Main.strings`, `MainRich.strings`, `Interface.strings`: меню, настройки, диалоги, облако и архивы.
- `Results.strings`, `Results.stringsdict`: результаты, статистика и множественные формы для публикации результатов.
- `Training.strings`: свои примеры, игры, редакторы, история и Premium.
- `AgeAssurance.strings`, `GameCenter.strings`, `InfoPlist.strings`: системные сообщения iOS, Game Center и запрос разрешения на отслеживание.

Переводы общих функций взяты из Android; отсутствующие там сообщения iOS переведены отдельно в `tools/localization/parity.<язык>.json`. Идентификаторы формул, математические обозначения, название приложения и общие ресурсы без переводов используются так же, как в Android. В Swift-таблицах сохранены типы, номера и точность аргументов формата; в Catalog/Steps сохранён Android-формат, используемый C++-мостом. Для `fil` учтён формат Android BCP-47. Языки зарегистрированы в `Math_Tricks.xcodeproj/project.pbxproj` (`knownRegions`).

Для существующих арабского, персидского и иврита обновлены Android-переводы в `Catalog`, `Steps`, `Results`, `Main`, `MainRich`, `Interface`, `Training` и формы `Results.stringsdict`. Сохранены отдельные тексты iOS для облачных операций и покупки PRO. Обрабатываются Android-последовательности Unicode, в том числе персидский разделитель `\u200c`.

## RTL

Сопоставлены Android `other/RtlText.java`, `FittingExpressionLayout`, `TrickStepManager`, игровые XML-разметки, редактор своих примеров, таблица умножения, таблицы статистики и `ColorSpectrumView`. В iOS уже были зеркалирование навигационных иконок, жест возврата от соответствующего края, RTL-геометрия статистики и цветовых регуляторов; они сохранены.

| Файл | Методы / свойства | Изменение |
|---|---|---|
| `Design/AppBidi.swift` | `containsRTL`, `mixed`, `value`, `format` | Изоляция латиницы, чисел, скобок, знаков и подставляемых значений в RTL-тексте; сохранение атрибутов и переносов строк. |
| `Design/AppBidi.swift` | `stepDescription`, `leftToRight`, `math`, `leadingAlignment`, `trailingAlignment` | Цифры 0–9 в описаниях шагов как в Android, направление математики слева направо и выравнивание по логическому краю. Изменяется только представление, исходные формулы и сохранённые данные не меняются. |
| `Design/AppTypography.swift` | `AppLabel.text`, `attributedText`, `isMathText`, `init` | Общая обработка смешанного текста; отдельный режим математических подписей; естественное выравнивание. |
| `Catalog/AndroidRichText.swift` | `inline`, `attributed`, `CatalogCell.init` | Сохранение HTML-оформления при RTL, направление абзацев, отдельное направление для формул, учёт направления в кэше и выравнивание статуса. |
| `Main/MainText.swift` | `richFormat`, `format` | Корректное направление подставляемых строк в локализованных сообщениях. |
| `Main/MainMenuViewController.swift` | `rebuildLayout` | Выравнивание счётчиков серии по правилам Android для RTL и горизонтального экрана. |
| `Game/GameViewController.swift` | `buildContent`, `rebuildLayout` | Клавиатура, варианты и логические кнопки сохраняют порядок LTR; формула логического ответа LTR; показатели выравниваются по направлению интерфейса. |
| `Game/FittingMathExpressionView.swift` | `init` | Направление обеих частей математического выражения закреплено слева направо. |
| `Multiplayer/PlayerInputBoard.swift` | `init` | Фиксированный порядок клавиш и формул; выравнивание счётчиков справа/слева по языку. |
| `Game/SolutionViewController.swift` | `buildContent` | В режиме Duo кнопка возврата привязана к логическому началу безопасной области. |
| `Game/Solutions/BooleanSolutionLabel.swift` | `init`, `configure` | Математическое объяснение LTR с сохранением цветов и HTML. |
| `Game/Solutions/SolutionSchemeView.swift` | `init` | LTR для схем без изменения индексов символов и координат стрелок. |
| `Game/Solutions/SolutionStepRow.swift` | `init`, `apply` | Описания с изолированными математическими фрагментами, нормализация цифр, LTR-подсказки. |
| `Game/Solutions/SolutionSchemeShare.swift` | `make` | Аналогичная обработка описаний и формул в экспортируемом изображении решения. |
| `Training/TrainingViewController.swift` | `TrainingScreen.field` | Поля формул, операндов, преобразований и чисел вводятся LTR; названия следуют языку пользователя. |
| `Training/TrainingEditors.swift` | `buildContent`, `renderOperands` | Порядок математических клавиш, переменных и формулы предпросмотра сохраняется LTR. |
| `Training/CustomGameViewController.swift` | `CustomInputBoard.init` | Цифровые клавиши, варианты, логические кнопки, выражения и ответы LTR. |
| `Training/TrainingFormula.swift` | `TrainingText.format` | Правильное направление цен, названий и других строковых аргументов. |
| `Statistics/ResultComponents.swift` | `ResultText.format`, `ResultUI.label`, `ResultColumnsView.init` | Смешанный текст в результатах и статистике; математические строки результатов LTR. |
| `Statistics/ResultShareCard.swift` | `make` | Математические строки в экспортируемой карточке сохраняют порядок LTR. |
| `Settings/FontSamplePreview.swift` | `buildGame` | Клавиатура предпросмотра повторяет LTR-порядок настоящей игры. |
| `Settings/TextAndKeypadViewController.swift` | `buildFont` | Числовой показатель размера текста выравнивается по логическому концу. |
| `Settings/SettingsViewController.swift` | `buildFooter` | Подписи политики, версии и даты учитывают RTL. |
| `Catalog/TricksViewController.swift` | `buildHeader` | Счётчик в заголовке учитывает RTL. |
| `Catalog/TrainingCatalogCell.swift` | `init` | Выравнивание прогресса по логическому концу. |
| `ByHeart/ByHeartViewController.swift` | `buildContent` | Выравнивание счётчика в заголовке по направлению интерфейса. |
| `ByHeart/MultiplicationTableViewController.swift` | `MultiplicationTableCanvas.init` | Таблица умножения сохраняет математический порядок LTR. |

## Импорт

- `tools/import_language_parity.py`: отдельный воспроизводимый импорт новых языков; `--refresh-rtl` обновляет Android-тексты трёх существовавших RTL-локалей, сохраняя отдельные формулировки iOS. `--list-native` выводит сообщения, для которых нет Android-источника. Генерирует `docs/LANGUAGE_PARITY_REPORT.json`.
- `tools/localization/parity.{az,cs,fil,gu,hi,mr,ms,nl,sv,ta,te,ur}.json`: отдельные переводы сообщений iOS.
- `tools/import_localizations.py`: правильный код `fil` и вызов дополнительного импорта.
- `tools/import_cloud_localizations.py`: дополнительные локали обслуживает новый импортёр, существующие переводы облака сохраняют прежнюю схему генерации.
- `tools/import_result_resources.py`: соответствие `fil` → `values-b+fil`.

## Проверка

Выполнена компиляция Debug для `generic/platform=iOS`, без подписи. Тесты не запускались; установка и запуск на устройстве не выполнялись. Визуальную проверку на устройстве пользователь выполняет самостоятельно по правилам проекта. Журнал компиляции: `/tmp/math_tricks_language_build.log`.
