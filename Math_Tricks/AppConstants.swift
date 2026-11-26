/// Настройки для ручной проверки. После изменения пересоберите приложение.
/// Действуют в Debug и Release. Перед публикацией поставьте все значения false.
nonisolated enum AppConstants {

    /// Дата выпуска, отображаемая рядом с версией в настройках (yyyy.MM.dd).
    static let releaseDate = "26.11.2026"

    static let useTestAds = false
    /// true — считать, что App Store вернул CHN.
    static let simulateMainlandChinaStorefront = false
    static let ENABLE_PREMIUM_SIMULATION = false
    static let simulatePro = ENABLE_PREMIUM_SIMULATION
    static let unlockAllLevels = false
    /// true — тестировать анимации тем на устройствах ниже стандартного порога GPU.
    static let bypassThemeMotionHardwareLimit = false
    /// true — не отправлять символы в Firebase; false — отправка включена.
    static let crashlyticsTestMode = false
    
}
