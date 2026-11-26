# Свои примеры в дневной серии

## iOS

- `Math_Tricks/Daily/DailySettingsViewController.swift`: `buildContent`, `updateSource`, `chooseCustom`, `selectExamples`, `update` — отдельные карточки уровня/цели и выбора источника, радиокнопки с отступами 12 pt, читаемый закрытый пункт PRO и открытие оплаты. Числа уровня и цели оформлены одинаково. Выбор источника расположен после уровня и цели; примечание не добавляется.
- `Math_Tricks/Daily/DailyCustomPractice.swift`: отдельный список выбранных своих примеров, привязанный к владельцу. `DailyPracticeChoice.apply` учитывает тему; `DailyCustomExamplesViewController` позволяет выбрать несколько примеров, проверяет генерацию перед сохранением. `showEmpty` объясняет необходимость создания примеров и предлагает переход на вкладку «Свои примеры»; внутренние отступы диалога 24 pt.
- `Math_Tricks/Navigation/AppNavigation.swift`, `startDailyPractice` — запуск выбранных своих примеров с уровнем серии; при отсутствии доступа используются трюки. После выполнения дневной цели повторный запуск разрешён и для трюков, и для своих примеров.
- `Math_Tricks/Training/CustomGameViewController.swift`: `act`, `persist`, `finish`, `render`, `CustomInputBoard.render` — ежедневный счётчик и постоянно видимый прогрессбар, сохранение принятого ответа в дневной прогресс до следующего примера, завершение при достижении цели. Дневной запуск не перезаписывает сохранённую обычную свою игру и не сохраняет фиктивную конфигурацию в списке игр.
- `Math_Tricks/Design/AppDialogViewController.swift`: дополнительный параметр `contentPadding`; прежние диалоги сохраняют свои отступы.
- `Math_Tricks/Resources/en.lproj/Training.strings`, `ru.lproj/Training.strings`: пояснение пустого списка и кнопка перехода.

Будильник в iOS не добавлялся. Проект ios-legacy не менялся.

## Android — дополнительные правки этого запроса

- `activity/OptionsNotificationFragment.java`, `showCustomSelection`: пустой список открывает пояснение с кнопкой перехода в «Свои примеры», у списка и сообщения добавлены внутренние отступы 24 dp.
- `training/CustomChallenge.java`, `arguments`: дневная игра использует режим без ограничения времени, как обычная дневная игра.
- `player/PlayerCustom.java`, `updateChrome`: разрешено дополнение обновления интерфейса в дневном режиме.
- `game/GameCustomFragment.java`, `createPlayer`, `configureGameNotification`: прогрессбар восстанавливается при каждом обновлении таймера; игра закрывается при достижении цели во время решения, а повторный запуск после уже выполненной цели остаётся доступен.
- `res/values/strings_custom_training.xml`, `res/values-ru/strings_custom_training.xml`: пояснение и переход для пустого списка.

Проверка: компиляция Android `:app:assembleDebug --offline` и iOS `xcodebuild` Debug для generic/platform=iOS без подписи. Тесты и установка на устройства не выполнялись.
