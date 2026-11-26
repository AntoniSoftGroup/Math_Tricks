import Foundation

/// Keep the user's language, region and separators while displaying decimal digits as 0–9.
nonisolated enum AppNumberNotation {
    static var locale: Locale {
        var components = Locale.components(fromIdentifier: Locale.current.identifier)
        components["numbers"] = "latn"
        return Locale(identifier: Locale.identifier(fromComponents: components))
    }

    /// StoreKit prices and other preformatted values may use a different locale.
    static func digits(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            guard scalar.properties.generalCategory == .decimalNumber,
                  let digit = scalar.properties.numericValue, (0...9).contains(digit) else { return scalar }
            return UnicodeScalar(48 + Int(digit))!
        }))
    }

    static func date(_ value: Date, dateStyle: DateFormatter.Style, timeStyle: DateFormatter.Style) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = dateStyle
        formatter.timeStyle = timeStyle
        return digits(formatter.string(from: value))
    }
}
