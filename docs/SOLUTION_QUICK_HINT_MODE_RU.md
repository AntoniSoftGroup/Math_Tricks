# Режим краткой подсказки в iOS

Изменены iOS и Android; ios-legacy не менялся.

## iOS

- `Math_Tricks/Game/SolutionViewController.swift`, `buildContent`, `setQuickHintMode`, `render`, `viewDidLayoutSubviews`: кнопка с иконкой над таблицей умножения; переключение между пошаговым Solution и общим обзором без наложения отдельного окна; клавиатура скрыта в обзоре. Выбор сохраняется в UserDefaults `solution.quickHintMode` и применяется при следующем открытии. Пошаговый ввод и текущий шаг не сбрасываются.
- `Math_Tricks/Game/Solutions/SolutionQuickHintOverview.swift`: прозрачный экран с поверхностью/рамкой схемы, без заголовка «Краткая подсказка». Общий скролл содержит увеличенную подсказку, решённую финальную схему и все шаги. Кнопка «Схема по шагам» возвращает интерактивный режим. «Назад» использует стандартные размеры и привязку к координатам кнопок игры/Solution.
- `Math_Tricks/Game/Solutions/BooleanSolutionLabel.swift`, `configure`: добавлен необязательный коэффициент размера формулы; только обзор использует увеличение на 10%, остальные места сохраняют размер.
- `Math_Tricks/Resources/en.lproj/Interface.strings`, `ru.lproj/Interface.strings`: подпись «Схема по шагам».

## Android

- `SolutionQuickHintView.java`: текст над схемой увеличен с 18 до 20 sp; `alignBackButton`/`alignBackTo` выравнивают кнопку по фактическим координатам стрелки игры.
- `SolutionFragment.java`, `gameBackAnchor`, `onViewCreated`, `showQuickHintOverview`: одинаковый ориентир возврата для обычного Solution и краткой подсказки, в том числе после смены ориентации.

Проверка: Android `:app:assembleDebug --offline` и iOS Debug `xcodebuild` для generic/platform=iOS без подписи — успешны. Тесты, установка и запуск на устройствах не выполнялись.
