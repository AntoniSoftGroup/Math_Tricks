import UIKit

/// Direction is presentation only: formulas, identifiers and saved data stay intact.
nonisolated enum AppBidi {
    private static let rtl = try? NSRegularExpression(pattern: "[\\p{Hebrew}\\p{Arabic}]")
    private static let ltrRun = try? NSRegularExpression(pattern: "[+−(\\[{-]*[A-Za-z0-9√∛∜][A-Za-z0-9 \\u00a0.,:;!?%‰+−*/×÷=<>≤≥≠→←^²³⁴⁵⁶⁷⁸⁹√∛∜()\\[\\]{}_-]*")

    static func containsRTL(_ text: String) -> Bool {
        rtl?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// Keep Latin/math runs together in RTL prose, including brackets and signs.
    /// Work backwards in UTF-16 so HTML spans and TextKit ranges remain valid.
    static func mixed(_ value: NSAttributedString) -> NSAttributedString {
        let text = value.string
        guard containsRTL(text), !text.unicodeScalars.contains(where: { (0x2066...0x2069).contains($0.value) }) else { return value }
        let source = text as NSString
        let result = NSMutableAttributedString(attributedString: value)
        let punctuation = CharacterSet(charactersIn: " \u{00a0}.,:;!?")
        for match in (ltrRun?.matches(in: text, range: NSRange(location: 0, length: source.length)) ?? []).reversed() {
            let start = match.range.location
            var end = NSMaxRange(match.range)
            while end > start, let scalar = UnicodeScalar(source.character(at: end - 1)), punctuation.contains(scalar) { end -= 1 }
            while end > start {
                let close = source.character(at: end - 1)
                let pairs: [UInt16: UInt16] = [41: 40, 93: 91, 125: 123]
                guard let open = pairs[close] else { break }
                var balance = 0
                for index in start..<end {
                    let c = source.character(at: index)
                    if c == open { balance += 1 } else if c == close { balance -= 1 }
                }
                if balance >= 0 { break }
                end -= 1
            }
            guard end > start else { continue }
            result.insert(NSAttributedString(string: "\u{2069}", attributes: value.attributes(at: end - 1, effectiveRange: nil)), at: end)
            result.insert(NSAttributedString(string: "\u{2066}", attributes: value.attributes(at: start, effectiveRange: nil)), at: start)
        }
        return result
    }

    static func mixed(_ text: String) -> String { mixed(NSAttributedString(string: text)).string }

    /// Android displays step-description digits in the same 0–9 notation as its equations.
    static func stepDescription(_ text: String) -> String {
        AppNumberNotation.digits(text)
    }

    static func stepSeparator(after title: String) -> String {
        // Keep the dash outside the LTR runs for the step number and any following formula.
        containsRTL(title) ? "\u{200F} - \u{200F}" : " - "
    }

    /// A substituted price, address or user name may have its own direction.
    static func value(_ text: String) -> String {
        guard isRightToLeftLanguage,
              !text.unicodeScalars.contains(where: { (0x2066...0x2069).contains($0.value) }) else { return text }
        return "\u{2068}" + text + "\u{2069}"
    }

    static var isRightToLeftLanguage: Bool {
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        return NSLocale.characterDirection(forLanguage: language) == .rightToLeft
    }

    static func format(_ pattern: String, arguments: [CVarArg]) -> String {
        let displayed: [CVarArg] = containsRTL(pattern) ? arguments.map { argument in
            if let text = argument as? String { return value(text) }
            return argument
        } : arguments
        return AppNumberNotation.digits(String(format: pattern, locale: AppNumberNotation.locale, arguments: displayed))
    }

    static func leftToRight(_ value: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: value)
        result.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: result.length)) { style, range, _ in
            let paragraph = (style as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
            paragraph.baseWritingDirection = .leftToRight
            result.addAttribute(.paragraphStyle, value: paragraph, range: range)
        }
        result.addAttribute(.writingDirection, value: [NSWritingDirection.leftToRight.rawValue | NSWritingDirectionFormatType.override.rawValue], range: NSRange(location: 0, length: result.length))
        return result
    }

    @MainActor static func leadingAlignment(in view: UIView) -> NSTextAlignment {
        view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? .right : .left
    }

    @MainActor static func trailingAlignment(in view: UIView) -> NSTextAlignment {
        view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? .left : .right
    }

    @MainActor static func ordinal(_ number: Int, in view: UIView) -> NSAttributedString {
        let digits = String(format: "%02d", number)
        let text = view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? ".\(digits)" : "\(digits)."
        return leftToRight(NSAttributedString(string: text))
    }

    @MainActor static func math(_ view: UIView) {
        view.semanticContentAttribute = .forceLeftToRight
        (view as? AppLabel)?.isMathText = true
        if let field = view as? UITextField {
            field.textAlignment = .left
            field.defaultTextAttributes[.writingDirection] = [NSWritingDirection.leftToRight.rawValue | NSWritingDirectionFormatType.override.rawValue]
        }
    }
}
