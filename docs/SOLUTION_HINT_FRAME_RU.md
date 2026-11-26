# Краткая подсказка внутри рамки схемы

Изменены Android и iOS. Проект ios-legacy не менялся.

- Android: `app/src/main/res/layout/alert_dialog_solution_text.xml` — контейнер `solution_quick_hint` перенесён внутрь `ll_solution_step_card`, перед областью схемы, без отдельного фона.
- Android: `app/src/main/java/example/matharithmetics/game/SolutionFragment.java`, `applyTimelyCardColors` — подсказка больше не получает отдельную рамку в цветных темах; используется общая рамка схемы.
- iOS: `Math_Tricks/Game/SolutionViewController.swift`, `buildContent`, `render` — подсказка и схема находятся на общей поверхности `diagramSurface`; отдельная поверхность подсказки удалена. Порядок «подсказка над схемой» сохраняется в обеих ориентациях.

Проверка: компиляция Android Debug и iOS Debug без подписи. Тесты, установка и запуск на устройствах не выполнялись.
