import Foundation

nonisolated enum TrainingText {
    private static let english = Bundle.main.path(forResource:"en",ofType:"lproj").flatMap(Bundle.init(path:))
    static func text(_ key: String) -> String {
        Bundle.main.localizedString(forKey:key,value:english?.localizedString(forKey:key,value:key,table:"Training"),table:"Training")
    }
    static func format(_ key: String, _ args: CVarArg...) -> String { AppBidi.format(text(key), arguments: args) }
    static var modes: [String] { ["ct_mode_endless", "ct_mode_assault", "ct_mode_race", "ct_mode_free"].map(text) }
}

nonisolated struct TrainingFormulaError: LocalizedError {
    var key: String
    var detail: String = ""
    var errorDescription: String? {
        let pattern = TrainingText.text("ct_preview_error_" + key)
        if pattern.contains("%1$d") { return String(format: pattern, Int(detail) ?? 1) }
        if pattern.contains("%@") || pattern.contains("%1$@") { return String(format: pattern, detail) }
        return pattern
    }
}

/// Bounded arithmetic syntax, shared by operand ranges, formulas and score rules.
nonisolated enum TrainingFormula {
    static let maximumLength = 512
    private static let exponentCharacters = Array(zip("0123456789-A", "⁰¹²³⁴⁵⁶⁷⁸⁹⁻ᴬ"))
    private static let powerCall = try! NSRegularExpression(pattern: #"(?i)(?<![\p{L}\p{M}_])pow\s*\("#)

    private struct Notation {
        let text: NSMutableString
        var selection: NSRange?

        init(_ source: String, selection: NSRange? = nil) {
            text = NSMutableString(string: source)
            self.selection = selection
        }

        mutating func replace(_ range: NSRange, with value: String) {
            if let selection {
                let end = NSMaxRange(range)
                let length = value.utf16.count
                func offset(_ position: Int) -> Int {
                    if position <= range.location { return position }
                    if position >= end { return position + length - range.length }
                    return range.location + min(position - range.location, length)
                }
                let start = offset(selection.location)
                self.selection = NSRange(location: start, length: offset(NSMaxRange(selection)) - start)
            }
            text.replaceCharacters(in: range, with: value)
        }
    }

    static func displayNotation(_ source: String, raisesPowers: Bool = true) -> String {
        var notation = Notation(source)
        displayNotation(&notation, raisesPowers: raisesPowers)
        return notation.text as String
    }

    private static func displayNotation(_ notation: inout Notation, raisesPowers: Bool) {
        displayPowers(&notation)
        roots(&notation, forDisplay: true)
        let text = notation.text
        if raisesPowers {
            let powers = try! NSRegularExpression(pattern: #"\^(?:\((-?[0-9]+|A)\)|(-?[0-9]+|A)(?![A-Za-z0-9.]))(?!\^)"#)
            let value = text as String
            for match in powers.matches(in: value, range: NSRange(location: 0, length: text.length)).reversed() {
                let group = match.range(at: 1).location == NSNotFound ? 2 : 1
                let exponent = text.substring(with: match.range(at: group))
                let raised = exponent.compactMap { digit in exponentCharacters.first { $0.0 == digit }?.1 }
                notation.replace(match.range, with: String(raised))
            }
        }
        replaceOperators(in: text, pairs: [("*", "×"), ("/", "÷"), ("-", "−")])
    }

    static func editorNotation(_ source: String, showingFunctions: Bool, selection: NSRange) -> (String, NSRange) {
        var notation = Notation(source, selection: selection)
        if showingFunctions {
            sourceNotation(&notation, nameSquareRoot: true)
            if let named = functionNotation(notation.text as String, selection: notation.selection),
               let mappedSelection = named.selection {
                return (named.text, mappedSelection)
            }
        } else {
            displayNotation(&notation, raisesPowers: false)
        }
        return (notation.text as String, notation.selection ?? selection)
    }

    static func functionNotation(_ source: String, insertingAt offset: Int? = nil,
                                 selection: NSRange? = nil) -> (text: String, caret: Int?, selection: NSRange?)? {
        guard source.contains("^") else { return nil }
        let characters = Array(source)
        var parser = Parser(source: characters.map { character in
            switch character {
            case "×": return "*"
            case "÷": return "/"
            case "−": return "-"
            default: return character
            }
        })
        parser.powerRewrites = []
        _ = try? parser.sum()
        guard let rewrites = parser.powerRewrites, !rewrites.isEmpty else { return nil }
        let insertedOperator = offset.map { source.distance(from: source.startIndex, to: String.Index(utf16Offset: $0, in: source)) }
        if let insertedOperator, !rewrites.contains(where: { $0.operatorIndex == insertedOperator }) { return nil }

        let length = characters.count
        var openings = Array(repeating: 0, count: length + 1)
        var closings = openings
        var separators: Set<Int> = [], omitted: Set<Int> = []
        for power in rewrites {
            openings[power.base] += 1
            closings[power.end] += 1
            separators.insert(power.operatorIndex)
            var start = power.operatorIndex + 1, end = power.end
            while start < end && characters[start].isWhitespace { start += 1 }
            while start < end && characters[end - 1].isWhitespace { end -= 1 }
            if isParenthesized(characters[start..<end]) {
                omitted.insert(start)
                omitted.insert(end - 1)
            }
        }
        var result = ""
        var caret: Int?
        var start: Int?, end: Int?
        var sourceOffset = 0
        for index in 0...length {
            result += String(repeating: ")", count: closings[index])
            if let insertedOperator, index == insertedOperator + 2 { caret = result.utf16.count }
            if let selection {
                if selection.location == sourceOffset { start = result.utf16.count }
                if NSMaxRange(selection) == sourceOffset { end = result.utf16.count }
            }
            result += String(repeating: "pow(", count: openings[index])
            if index < length {
                if !omitted.contains(index) { result.append(separators.contains(index) ? "," : characters[index]) }
                if selection != nil { sourceOffset += String(characters[index]).utf16.count }
            }
        }
        let mapped = start.flatMap { start in end.map { NSRange(location: start, length: $0 - start) } }
        return result.utf16.count <= maximumLength ? (result, caret, mapped) : nil
    }

    private static func isParenthesized(_ value: ArraySlice<Character>) -> Bool {
        guard value.first == "(", value.last == ")" else { return false }
        var depth = 0
        for index in value.indices {
            if value[index] == "(" { depth += 1 }
            if value[index] == ")" {
                depth -= 1
                if depth == 0 { return index == value.endIndex - 1 }
            }
        }
        return false
    }

    private static func displayPowers(_ notation: inout Notation) {
        let text = notation.text
        let source = text as String
        for call in powerCall.matches(in: source, range: NSRange(location: 0, length: text.length)).reversed() {
            let start = NSMaxRange(call.range)
            var depth = 1
            var separator: Int?
            for index in start..<text.length {
                switch text.character(at: index) {
                case 40: depth += 1
                case 41: depth -= 1
                case 44 where depth == 1: separator = index
                default: break
                }
                guard depth == 0 else { continue }
                if let separator {
                    let rawBase = text.substring(with: NSRange(location: start, length: separator - start))
                    let base = rawBase.trimmingCharacters(in: .whitespacesAndNewlines)
                    let baseStart = base.isEmpty ? separator : start + (rawBase as NSString).range(of: base, options: .literal).location
                    let baseEnd = baseStart + base.utf16.count
                    let simpleBase = base.allSatisfy { $0.isLetter || $0.isNumber || $0 == "." }
                    let groupBase = !simpleBase && !isParenthesized(Array(base)[...])
                    let tail = text.substring(from: index + 1).drop(while: \.isWhitespace)
                    let groupPower = tail.first == "^"
                    // Preserve the ranges of both arguments while replacing the surrounding syntax.
                    if groupPower { notation.replace(NSRange(location: index, length: 1), with: "))") }
                    notation.replace(NSRange(location: baseEnd, length: separator + 1 - baseEnd), with: groupBase ? ")^(" : "^(")
                    notation.replace(NSRange(location: call.range.location, length: baseStart - call.range.location),
                                     with: (groupPower ? "(" : "") + (groupBase ? "(" : ""))
                }
                break
            }
        }
    }

    static func rootPrefix(_ degree: Int) -> String {
        guard degree != 2 else { return "√(" }
        return String(String(degree).compactMap { digit in exponentCharacters.first { $0.0 == digit }?.1 }) + "√("
    }

    static func sourceNotation(_ display: String) -> String {
        var notation = Notation(display)
        sourceNotation(&notation)
        return notation.text as String
    }

    private static func sourceNotation(_ notation: inout Notation, nameSquareRoot: Bool = false) {
        roots(&notation, forDisplay: false, nameSquareRoot: nameSquareRoot)
        let text = notation.text
        let powers = try! NSRegularExpression(pattern: "[⁰¹²³⁴⁵⁶⁷⁸⁹⁻ᴬ]+")
        let value = text as String
        for match in powers.matches(in: value, range: NSRange(location: 0, length: text.length)).reversed() {
            let raised = text.substring(with: match.range)
            let exponent = raised.compactMap { symbol in exponentCharacters.first { $0.1 == symbol }?.0 }
            notation.replace(match.range, with: "^" + String(exponent))
        }
        replaceOperators(in: text, pairs: [("×", "*"), ("÷", "/"), ("−", "-")])
    }

    private static func replaceOperators(in text: NSMutableString, pairs: [(String, String)]) {
        for (symbol, replacement) in pairs {
            text.replaceOccurrences(of: symbol, with: replacement, range: NSRange(location: 0, length: text.length))
        }
    }

    private static func roots(_ notation: inout Notation, forDisplay: Bool, nameSquareRoot: Bool = false) {
        let pattern = forDisplay ? #"(?i)(?<![\p{L}\p{M}_])(sqrt|root)\s*\("# : #"([⁰¹²³⁴⁵⁶⁷⁸⁹]*)√\("#
        let regex = try! NSRegularExpression(pattern: pattern)
        let text = notation.text
        let source = text as String
        for match in regex.matches(in: source, range: NSRange(location: 0, length: text.length)).reversed() {
            let start = NSMaxRange(match.range)
            let token = text.substring(with: match.range(at: 1))
            var depth = 1
            var separator: Int?
            for index in start..<text.length {
                let character = text.character(at: index)
                if character == 40 { depth += 1 }
                if character == 41 { depth -= 1 }
                if character == 44 && depth == 1 { separator = index }
                guard depth == 0 else { continue }
                if forDisplay {
                    let end = token.lowercased() == "root" ? separator : index
                    if let end {
                        let degree = end == index ? 2 : Int(text.substring(with: NSRange(location: end + 1, length: index - end - 1)).trimmingCharacters(in: .whitespaces))
                        if let degree, (2...12).contains(degree) {
                            if end != index {
                                notation.replace(NSRange(location: end, length: index - end + 1), with: ")")
                            }
                            notation.replace(match.range, with: rootPrefix(degree))
                        }
                    }
                } else {
                    let degree = String(token.compactMap { symbol in exponentCharacters.first { $0.1 == symbol }?.0 })
                    if degree.isEmpty && nameSquareRoot {
                        notation.replace(match.range, with: "sqrt(")
                    } else {
                        notation.replace(NSRange(location: index, length: 1), with: "," + (degree.isEmpty ? "2" : degree) + ")")
                        notation.replace(match.range, with: "root(")
                    }
                }
                break
            }
        }
    }

    indirect enum Node: Sendable {
        case number(Decimal), variable(String), unary(Bool, Node), binary(Character, Node, Node), function(String, [Node])
        func value(_ vars: [String: Decimal]) throws -> Decimal {
            let result: Decimal
            switch self {
            case .number(let v): result = v
            case .variable(let name):
                guard let v = vars[name] else { throw TrainingFormulaError(key: "variable", detail: name) }; result = v
            case .unary(let minus, let n): let v = try n.value(vars); result = minus ? -v : v
            case .binary(let op, let left, let right):
                let a = try left.value(vars), b = try right.value(vars)
                switch op {
                case "+": result = a + b
                case "-": result = a - b
                case "*": result = a * b
                case "/": guard b != 0 else { throw TrainingFormulaError(key: "zero_divisor") }; result = a / b
                case "%":
                    guard b != 0 else { throw TrainingFormulaError(key: "zero_divisor") }
                    let q = a / b; result = a - rounded(q, scale: 0, mode: q < 0 ? .up : .down) * b
                default: result = try power(a, b)
                }
            case .function(let name, let args):
                let v = try args.map { try $0.value(vars) }; let a = v[0]
                switch name {
                case "MIN": result = min(a, v[1])
                case "MAX": result = max(a, v[1])
                case "ABS": result = abs(a)
                case "FLOOR": result = rounded(a, scale: 0, mode: .down)
                case "CEIL": result = rounded(a, scale: 0, mode: .up)
                case "ROUND":
                    let n = v.count == 1 ? 0 : try integer(v[1], in: 0...6, key: "rounding")
                    result = rounded(a, scale: n)
                case "POW": result = try power(a, v[1])
                default:
                    let n = name == "SQRT" ? 2 : try integer(v[1], in: 2...12, key: "root_degree")
                    guard a >= 0 || n % 2 == 1 else { throw TrainingFormulaError(key: "negative_root") }
                    let value = pow(abs(NSDecimalNumber(decimal: a).doubleValue), 1 / Double(n)) * (a < 0 ? -1 : 1)
                    guard value.isFinite else { throw TrainingFormulaError(key: "calculation") }
                    let nearest = Decimal(value.rounded())
                    result = (try? power(nearest, Decimal(n))) == a ? nearest : Decimal(value)
                }
            }
            return try bounded(result)
        }
    }
    static func number(_ v: Decimal) -> String { NSDecimalNumber(decimal: v).stringValue }
    static func rounded(_ value: Decimal, scale: Int, mode: Decimal.RoundingMode = .plain) -> Decimal {
        var input = value, output = Decimal(); NSDecimalRound(&output, &input, scale, mode); return output
    }
    static func bounded(_ value: Decimal) throws -> Decimal {
        guard !value.isNaN, abs(value) <= Decimal(1_000_000_000_000 as Int64) else { throw TrainingFormulaError(key: "limit") }; return value
    }
    static func decimal(_ value: Decimal) throws -> Decimal {
        let v = try bounded(value)
        guard rounded(v, scale: 6) == v else { throw TrainingFormulaError(key: "decimal_places") }; return v
    }
    static func integer(_ value: Decimal, in range: ClosedRange<Int>, key: String) throws -> Int {
        guard value >= Decimal(range.lowerBound), value <= Decimal(range.upperBound), rounded(value, scale: 0) == value else { throw TrainingFormulaError(key: key) }
        return NSDecimalNumber(decimal: value).intValue
    }
    static func power(_ a: Decimal, _ b: Decimal) throws -> Decimal {
        let n = try integer(b, in: -12...12, key: "exponent")
        if n < 0 && a == 0 { throw TrainingFormulaError(key: "zero_divisor") }
        var v: Decimal = 1
        for _ in 0..<abs(n) { v = try bounded(v * a) }
        return try bounded(n < 0 ? 1 / v : v)
    }
    static func compile(_ source: String) throws -> Node {
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw TrainingFormulaError(key: "empty") }
        guard source.utf16.count <= maximumLength else { throw TrainingFormulaError(key: "too_long") }
        var p = Parser(source: Array(source.replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/").replacingOccurrences(of: "−", with: "-")))
        let n = try p.sum(); p.spaces(); guard p.index == p.source.count else { throw p.error }; return n
    }
    static func evaluate(_ source: String, _ vars: [String: Decimal]) throws -> Decimal { try compile(source).value(vars) }
    static func substitute(_ source: String, _ vars: [String: Decimal]) -> String {
        let regex = try! NSRegularExpression(pattern: "[A-Za-z]+")
        let text = NSMutableString(string: source)
        for match in regex.matches(in: source, range: NSRange(location: 0, length: text.length)).reversed() {
            if let v = vars[(source as NSString).substring(with: match.range).uppercased()] {
                text.replaceCharacters(in: match.range, with: v < 0 ? "(\(number(v)))" : number(v))
            }
        }
        return (text as String).replacingOccurrences(of: "*", with: "×").replacingOccurrences(of: "/", with: "÷")
    }
    private struct PowerRewrite {
        let base: Int, operatorIndex: Int, end: Int
    }

    private struct Parser {
        var source: [Character]; var index = 0; var depth = 0; var nodes = 0
        var powerRewrites: [PowerRewrite]?
        var error: TrainingFormulaError { TrainingFormulaError(key: "syntax", detail: String(index + 1)) }
        mutating func spaces() { while index < source.count && source[index].isWhitespace { index += 1 } }
        mutating func take(_ c: Character) -> Bool { spaces(); if index < source.count && source[index] == c { index += 1; return true }; return false }
        mutating func sum() throws -> Node {
            var a = try product()
            while true { if take("+") { a = .binary("+", a, try product()) } else if take("-") { a = .binary("-", a, try product()) } else { return a } }
        }
        mutating func product() throws -> Node {
            var a = try unary()
            while true {
                if take("*") { a = .binary("*", a, try unary()) } else if take("/") { a = .binary("/", a, try unary()) }
                else if take("%") { a = .binary("%", a, try unary()) } else { return a }
            }
        }
        mutating func unary() throws -> Node {
            depth += 1; defer { depth -= 1 }; guard depth <= 32 else { throw error }
            let positive = take("+")
            let negative = !positive && take("-")
            if positive || negative {
                spaces()
                guard index >= source.count || (source[index] != "+" && source[index] != "-") else { throw error }
                return .unary(negative, try unary())
            }
            let base = index
            let a = try atom()
            guard take("^") else { return a }
            let operatorIndex = index - 1
            if powerRewrites != nil, take("("), take(")") {
                powerRewrites?.append(PowerRewrite(base: base, operatorIndex: operatorIndex, end: index))
                return a
            }
            index = operatorIndex + 1
            let exponent = try unary()
            powerRewrites?.append(PowerRewrite(base: base, operatorIndex: operatorIndex, end: index))
            return .binary("^", a, exponent)
        }
        mutating func atom() throws -> Node {
            nodes += 1; guard nodes <= 128 else { throw error }
            if take("(") { let a = try sum(); guard take(")") else { throw error }; return a }
            spaces(); let start = index
            if index < source.count && (source[index].isNumber || source[index] == ".") {
                while index < source.count && (source[index].isNumber || source[index] == ".") { index += 1 }
                let raw = String(source[start..<index])
                guard raw.filter({ $0 == "." }).count <= 1, let v = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")) else { throw TrainingFormulaError(key: "number", detail: String(start + 1)) }
                return .number(try bounded(v))
            }
            while index < source.count && source[index].isASCII && source[index].isLetter { index += 1 }
            guard index > start else { throw error }; let name = String(source[start..<index]).uppercased()
            guard take("(") else { return .variable(name) }
            var args: [Node] = []
            if !take(")") { repeat { args.append(try sum()) } while take(","); guard take(")") else { throw error } }
            let binary = ["MIN", "MAX", "POW", "ROOT"].contains(name)
            guard binary || ["ABS", "ROUND", "FLOOR", "CEIL", "SQRT"].contains(name), name == "ROUND" ? (1...2).contains(args.count) : args.count == (binary ? 2 : 1) else { throw error }
            return .function(name, args)
        }
    }
}
