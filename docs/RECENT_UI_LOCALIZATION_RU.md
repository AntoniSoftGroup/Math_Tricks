# Локализация последних изменений — ios, 17 ноября 2026

Проверены Solution, краткая подсказка, переключатель схемы по шагам, дневная серия и выбор своих примеров. В Android дополнительно проверены будильник, челленджи, виджет и связанные сообщения.

Поддерживаемых языков: 38. Добавлено или уточнено строк в этом проекте: 292. Затронуто файлов приложения: 92.

## Что исправлено

- Добавлены переводы `solution_step_by_step`, `ct_daily_create_examples`, `ct_go_custom` для 36 языков, где они отсутствовали.
- В 21 языке дополнены подписи высоты панели подсказки. Для Android дополнены подписи масштаба, клавиатуры, ошибок загрузки, новых элементов будильника, виджета и ярлыков.
- Исправлены оставшиеся английские подписи сегодняшнего прогресса и дневной серии в азербайджанском, филиппинском, гуджарати, хинди, маратхи, тамильском, телугу и урду. Уточнены филиппинские подписи страховки и таблицы умножения, шведская краткая подпись серии.
- В iOS локализованы VoiceOver-подписи масштаба и клавиатуры. `SolutionViewController.buildContent()` и `rebuildKeyboard()` используют строки текущего языка; `render()` распознаёт переключатель клавиатуры по постоянному идентификатору, чтобы его работа не зависела от перевода.

## Проверка

- Android: проверены наличие 213 связанных ключей на всех 38 языках и параметры форматирования; пропусков и несовпадений не осталось.
- iOS: проверены связанные ключи Solution, серии и выбора своих примеров во всех 38 языках; проверены параметры и синтаксис 91 изменённого файла `.strings`.
- Android: `:app:assembleDebug --offline` — успешно.
- iOS: Debug, generic iOS device, `CODE_SIGNING_ALLOWED=NO` — успешно.
- Тесты, установка и запуск на устройствах не выполнялись.

Изменены Android и актуальный iOS. iOS Legacy и отдельные копии Android в Documents/Android и Desktop не менялись. Модуль будильника в iOS не добавлялся.

## Файлы этого проекта

Пути указаны относительно общей папки `Documents/Projects/Math_Tricks`. В списке только изменения этого запроса; предыдущие незавершённые правки не включены.

- `ios/Math_Tricks/Math_Tricks/Game/SolutionViewController.swift` — методы: `buildContent()`, `rebuildKeyboard()`, `render()`.
- `ios/Math_Tricks/Math_Tricks/Resources/ar.lproj/Interface.strings` — строк: 4.
- `ios/Math_Tricks/Math_Tricks/Resources/ar.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/az.lproj/Interface.strings` — строк: 4.
- `ios/Math_Tricks/Math_Tricks/Resources/az.lproj/Main.strings` — строк: 1.
- `ios/Math_Tricks/Math_Tricks/Resources/az.lproj/MainRich.strings` — строк: 1.
- `ios/Math_Tricks/Math_Tricks/Resources/az.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/be.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/be.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/bn.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/bn.lproj/Main.strings` — строк: 1.
- `ios/Math_Tricks/Math_Tricks/Resources/bn.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/cs.lproj/Interface.strings` — строк: 4.
- `ios/Math_Tricks/Math_Tricks/Resources/cs.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/de.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/de.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/el.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/el.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/en.lproj/Interface.strings` — строк: 3.
- `ios/Math_Tricks/Math_Tricks/Resources/es.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/es.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/fa.lproj/Interface.strings` — строк: 4.
- `ios/Math_Tricks/Math_Tricks/Resources/fa.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/fil.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/fil.lproj/Main.strings` — строк: 5.
- `ios/Math_Tricks/Math_Tricks/Resources/fil.lproj/MainRich.strings` — строк: 1.
- `ios/Math_Tricks/Math_Tricks/Resources/fil.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/fr.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/fr.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/gu.lproj/Interface.strings` — строк: 4.
- `ios/Math_Tricks/Math_Tricks/Resources/gu.lproj/Main.strings` — строк: 3.
- `ios/Math_Tricks/Math_Tricks/Resources/gu.lproj/MainRich.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/gu.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/he.lproj/Interface.strings` — строк: 4.
- `ios/Math_Tricks/Math_Tricks/Resources/he.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/hi.lproj/Interface.strings` — строк: 4.
- `ios/Math_Tricks/Math_Tricks/Resources/hi.lproj/Main.strings` — строк: 1.
- `ios/Math_Tricks/Math_Tricks/Resources/hi.lproj/MainRich.strings` — строк: 1.
- `ios/Math_Tricks/Math_Tricks/Resources/hi.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/hu.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/hu.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/id.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/id.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/it.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/it.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/ja.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/ja.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/ka.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/ka.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/ko.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/ko.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/mr.lproj/Interface.strings` — строк: 4.
- `ios/Math_Tricks/Math_Tricks/Resources/mr.lproj/Main.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/mr.lproj/MainRich.strings` — строк: 1.
- `ios/Math_Tricks/Math_Tricks/Resources/mr.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/ms.lproj/Interface.strings` — строк: 4.
- `ios/Math_Tricks/Math_Tricks/Resources/ms.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/nl.lproj/Interface.strings` — строк: 4.
- `ios/Math_Tricks/Math_Tricks/Resources/nl.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/pl.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/pl.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/pt.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/pt.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/ro.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/ro.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/ru.lproj/Interface.strings` — строк: 3.
- `ios/Math_Tricks/Math_Tricks/Resources/sv.lproj/Interface.strings` — строк: 4.
- `ios/Math_Tricks/Math_Tricks/Resources/sv.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/ta.lproj/Interface.strings` — строк: 4.
- `ios/Math_Tricks/Math_Tricks/Resources/ta.lproj/Main.strings` — строк: 1.
- `ios/Math_Tricks/Math_Tricks/Resources/ta.lproj/MainRich.strings` — строк: 1.
- `ios/Math_Tricks/Math_Tricks/Resources/ta.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/te.lproj/Interface.strings` — строк: 4.
- `ios/Math_Tricks/Math_Tricks/Resources/te.lproj/Main.strings` — строк: 1.
- `ios/Math_Tricks/Math_Tricks/Resources/te.lproj/MainRich.strings` — строк: 1.
- `ios/Math_Tricks/Math_Tricks/Resources/te.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/th.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/th.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/tr.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/tr.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/uk.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/uk.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/ur.lproj/Interface.strings` — строк: 4.
- `ios/Math_Tricks/Math_Tricks/Resources/ur.lproj/Main.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/ur.lproj/MainRich.strings` — строк: 1.
- `ios/Math_Tricks/Math_Tricks/Resources/ur.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/vi.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/vi.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/zh-Hans.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/zh-Hans.lproj/Training.strings` — строк: 2.
- `ios/Math_Tricks/Math_Tricks/Resources/zh-Hant.lproj/Interface.strings` — строк: 6.
- `ios/Math_Tricks/Math_Tricks/Resources/zh-Hant.lproj/Training.strings` — строк: 2.
