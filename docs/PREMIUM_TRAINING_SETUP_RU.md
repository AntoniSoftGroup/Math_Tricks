# Тренировка и Premium в iOS

В приложении `com.antoni.mathtricks.free` добавлены вкладки «Математические трюки», «Свои примеры», «Наизусть». Вкладки сохраняют выбранный раздел и положение списков. Старый отдельный вход «Наизусть» также остаётся доступным.

Создание, редактирование, дублирование, выбор шаблонов из всех 107 трюков, история последних 20 версий формулы и предпросмотр бесплатны. Примеры и настройки хранятся локально отдельно от прогресса встроенных трюков, в `Application Support/CustomTraining/content.json`. Файл сохраняется атомарно; ошибка чтения не приводит к перезаписи повреждённых данных пустым документом. Свои тренировки теперь входят в облачный документ `custom_training`, нативный архив iOS и переносимый Android-архив v6. При смене аккаунта используются отдельные локальные профили; подробности — в `IOS_CUSTOM_PROGRESS_RU.md`.

Для запуска своих игр нужен Premium. Четыре режима: бесконечный с таймаутом после последнего верного ответа, минутный штурм с настраиваемой длительностью, на время до заданного числа ответов, без времени. Настраиваются повышение уровня, подсказки, пропуски, их пополнение, формула счёта. Есть десятичные и отрицательные ответы, три способа ввода, игра вдвоём с перетягиванием, история последних 20 игр и графики, сброс рекорда отдельно от очистки статистики. Незавершённая игра сохраняется локально и продолжается из раздела своих примеров.

## Товары App Store Connect

Создать **одну группу подписок** с Reference Name `Math Tricks Premium`. Неделя и месяц — два отдельных товара одной группы с одинаковым уровнем доступа (Level 1). В отличие от Android base plans у Apple каждому сроку нужен отдельный Product ID.

| Тип | Reference Name | Product ID | Срок |
| --- | --- | --- | --- |
| Auto-Renewable Subscription | Math Tricks Premium Weekly | `math_tricks_premium_weekly` | 1 Week |
| Auto-Renewable Subscription | Math Tricks Premium Monthly | `math_tricks_premium_monthly` | 1 Month |
| Non-Consumable | Math Tricks Premium Lifetime | `math_tricks_premium_lifetime` | бессрочно, один платёж |
| Non-Consumable, существующий товар | Full Version | `remove_ads_v1` | бессрочно, один платёж |

Для обеих подписок создать **Introductory Offer → Free → 3 Days**, задать страны и даты действия. Право на бесплатный период определяется Apple; одна группа допускает один introductory offer для пользователя. Отдельный Product ID для триала не нужен. В коде текст «3 дня бесплатно» на кнопке оплаты показывается только при наличии соответствующего предложения App Store и подтверждённом праве на него.

Источники Apple: [introductory offers](https://developer.apple.com/help/app-store-connect/manage-subscriptions/set-up-introductory-offers-for-auto-renewable-subscriptions/), [группы подписок](https://developer.apple.com/app-store/subscriptions/).

Цены здесь не зашиты: выставить цены и доступность стран в App Store Connect для всех товаров. Для каждого заполнить локализации, описание, Review Information и скриншот окна Premium. Активный договор Paid Apps, банковские и налоговые реквизиты обязательны. Первые подписки прикрепить к отправляемой версии приложения.

## Права доступа

- `remove_ads_v1`: реклама отключена и все трюки доступны; свои игры не включены. Существующий ID и его владельцы сохранены.
- Неделя/месяц, включая триал: свои игры в одиночку и вдвоём, все трюки и отсутствие рекламы на срок действующего права Apple.
- Lifetime: те же возможности бессрочно.
- Создание и сохранение формул не требуют оплаты. При окончании подписки формулы, настройки, результаты, открытые за монеты трюки и прохождение не удаляются.
- StoreKit-права применяются поверх прогресса и не записываются как разблокировки за монеты. Уровни внутри трюков открываются прохождением.
- Отмена автопродления сохраняет оплаченный доступ до окончания периода. `currentEntitlements` учитывает действующие подписки и разрешённый Apple grace period; ожидающие и непроверенные покупки доступа не дают.
- Проверка выполняется при запуске, возвращении приложения, событиях транзакций, открытии окна и каждые 30 секунд. Нет отдельного сервера проверки или локальной выдачи Premium по неподписанному флагу.
- Покупка навсегда автоматически не отменяет уже действующую подписку. В окне есть предупреждение и управление подпиской Apple.
- Главная кнопка открывает полноэкранный Premium. При уже отключённой рекламе показывает `PRO` без значков. Владельцам постоянной полной версии повторно предлагается именно генератор, без списка уже купленных преимуществ.

## Флаг для ручной проверки

В `AppConstants.swift` добавлен `ENABLE_PREMIUM_SIMULATION` (по умолчанию `false`). Значение `true` включает Premium и запуск своих игр без покупки; прежний `simulatePro` ссылается на него. Перед публикацией оставить `false`. Флаг не экспортируется в прогресс и не создаёт покупку StoreKit.

## Проверка вручную

После создания товаров запустить на устройстве с Sandbox Apple Account. Проверить: бесплатный редактор без Premium; сохранение и выбор нескольких примеров; платный запуск; доступность триала новым пользователям; восстановление; отмену платежа и Ask to Buy; истечение ускоренной Sandbox-подписки; сохранность формул после истечения; lifetime; `remove_ads_v1` без доступа к своим играм. На уже выданном lifetime для повторной проверки подписок потребуется другой Sandbox-аккаунт или сброс покупок.

Тесты не запускались по правилам проекта; выполняется компиляция без установки и запуска.

## Изменения кода

- `TrainingViewController.swift`: `select`, `styleTabs`; контейнер вкладок. `CustomTrainingViewController`: `reload`, `launch`, `duplicate`, `delete`, `history`; списки примеров/игр и переходы.
- `TrainingEditors.swift`: `TrainingExampleEditor.capture/refreshPreview/save/requestBack`, `TrainingGameEditor.capture/save/updateMode`; редакторы и проверка изменений при выходе.
- `TrainingFormula.swift`: `compile/evaluate`, ограниченный parser и Decimal-вычисления; арифметика, степени, корни, округление и функции.
- `TrainingStore.swift`: `TrainingDefinition.generate/template`, `TrainingStore.change/save/record/best`; генерация, шаблоны и локальные данные.
- `TrainingSession.swift`: `TrainingPlayer.correct/wrong/tick/install`, `TrainingRun.save/saved`; состояния игры, счёт, время, восстановление.
- `CustomGameViewController.swift`: `generate/act/finish/retry`, `CustomInputBoard.render`; одиночная/совместная игра и ввод ответов.
- `TrainingStatisticsViewController.swift`: `refresh`; графики и очистка статистики.
- `AppPurchases.swift`: IDs, `validProduct/loadFullVersionProduct/readEntitlements/purchase/restorePurchases/present`; StoreKit 2 для старой покупки, подписок и lifetime.
- `PremiumViewController.swift`: `load/render/buy/restorePurchases`; окно тарифов, реальные цены, проверка триала, восстановление и управление подпиской.
- `AppNavigation.swift`: `makeScreen/pushTrainingScreen`; вход во вкладки и новые экраны.
- `MainMenuViewController.swift`: `fitBuyLabel`; общая кнопка Premium без цены единственного старого товара.
- `AndroidImages.swift`, пять новых наборов иконок, `TrainingTemplates.json`, `Training.strings` во всех 26 локалях: ресурсы из Android; упоминания Google Play заменены на App Store.

Изменялся только современный проект **iOS Math_Tricks**. **Android Math_Tricks**, **ios-legacy**, **AppStoreScreenshots** не изменялись. Имеющиеся до этой задачи правки экранов результатов/решений и `Interface.strings` сохранены.
