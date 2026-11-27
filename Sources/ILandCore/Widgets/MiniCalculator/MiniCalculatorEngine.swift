import Foundation
import Observation

public struct CalculationResult: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let expression: String
    public let formattedValue: String
    public let categoryLabel: String

    public init(
        id: UUID = UUID(),
        expression: String,
        formattedValue: String,
        categoryLabel: String
    ) {
        self.id = id
        self.expression = expression
        self.formattedValue = formattedValue
        self.categoryLabel = categoryLabel
    }
}

/// Pure Swift expression evaluator and unit converter safe for live keystroke evaluation.
public enum MiniCalculatorEngine {
    public static func evaluate(_ rawInput: String) -> CalculationResult? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let percent = evaluatePercentagePhrase(trimmed) {
            return percent
        }
        if let converted = evaluateUnitConversion(trimmed) {
            return converted
        }
        if let value = evaluateArithmetic(trimmed) {
            return CalculationResult(
                expression: trimmed,
                formattedValue: formatNumber(value),
                categoryLabel: "Math"
            )
        }
        return nil
    }

    // MARK: - Percentage Expressions

    private static func evaluatePercentagePhrase(_ input: String) -> CalculationResult? {
        // Pattern: "18% of 2400"
        let ofPattern = #"^\s*([+-]?\d+(?:\.\d+)?)\s*%\s+of\s+(.+)$"#
        if let regex = try? NSRegularExpression(pattern: ofPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: input, range: NSRange(input.startIndex..., in: input)),
           let pctRange = Range(match.range(at: 1), in: input),
           let baseRange = Range(match.range(at: 2), in: input),
           let pct = Double(input[pctRange]),
           let base = evaluateArithmetic(String(input[baseRange])) {
            let value = (pct / 100.0) * base
            return CalculationResult(
                expression: input,
                formattedValue: formatNumber(value),
                categoryLabel: "Percent"
            )
        }

        // Pattern: "2400 + 18%" or "2400 - 15%"
        let modPattern = #"^\s*(.+?)\s*([+-])\s*([+-]?\d+(?:\.\d+)?)\s*%\s*$"#
        if let regex = try? NSRegularExpression(pattern: modPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: input, range: NSRange(input.startIndex..., in: input)),
           let baseRange = Range(match.range(at: 1), in: input),
           let opRange = Range(match.range(at: 2), in: input),
           let pctRange = Range(match.range(at: 3), in: input),
           let base = evaluateArithmetic(String(input[baseRange])),
           let pct = Double(input[pctRange]) {
            let delta = base * (pct / 100.0)
            let result = input[opRange] == "+" ? base + delta : base - delta
            return CalculationResult(
                expression: input,
                formattedValue: formatNumber(result),
                categoryLabel: "Percent"
            )
        }

        return nil
    }

    // MARK: - Unit Conversion

    private enum UnitDimension {
        case mass
        case length
        case temperature
        case data
        case time
        case speed
        case volume
    }

    private struct LinearUnit {
        let dimension: UnitDimension
        let display: String
        let factorToBase: Double // g, m, bytes, sec, m/s, ml
    }

    private static let unitTable: [String: LinearUnit] = [
        // Mass (base: grams)
        "mg": LinearUnit(dimension: .mass, display: "mg", factorToBase: 0.001),
        "g": LinearUnit(dimension: .mass, display: "g", factorToBase: 1.0),
        "gram": LinearUnit(dimension: .mass, display: "g", factorToBase: 1.0),
        "grams": LinearUnit(dimension: .mass, display: "g", factorToBase: 1.0),
        "kg": LinearUnit(dimension: .mass, display: "kg", factorToBase: 1000.0),
        "lb": LinearUnit(dimension: .mass, display: "lb", factorToBase: 453.59237),
        "lbs": LinearUnit(dimension: .mass, display: "lb", factorToBase: 453.59237),
        "oz": LinearUnit(dimension: .mass, display: "oz", factorToBase: 28.349523125),

        // Length (base: meters)
        "mm": LinearUnit(dimension: .length, display: "mm", factorToBase: 0.001),
        "cm": LinearUnit(dimension: .length, display: "cm", factorToBase: 0.01),
        "m": LinearUnit(dimension: .length, display: "m", factorToBase: 1.0),
        "km": LinearUnit(dimension: .length, display: "km", factorToBase: 1000.0),
        "in": LinearUnit(dimension: .length, display: "in", factorToBase: 0.0254),
        "inch": LinearUnit(dimension: .length, display: "in", factorToBase: 0.0254),
        "inches": LinearUnit(dimension: .length, display: "in", factorToBase: 0.0254),
        "ft": LinearUnit(dimension: .length, display: "ft", factorToBase: 0.3048),
        "feet": LinearUnit(dimension: .length, display: "ft", factorToBase: 0.3048),
        "yd": LinearUnit(dimension: .length, display: "yd", factorToBase: 0.9144),
        "mi": LinearUnit(dimension: .length, display: "mi", factorToBase: 1609.344),
        "mile": LinearUnit(dimension: .length, display: "mi", factorToBase: 1609.344),
        "miles": LinearUnit(dimension: .length, display: "mi", factorToBase: 1609.344),

        // Data (base: bytes, binary IEC scale for dev ergonomics)
        "b": LinearUnit(dimension: .data, display: "B", factorToBase: 1.0),
        "kb": LinearUnit(dimension: .data, display: "KB", factorToBase: 1024.0),
        "mb": LinearUnit(dimension: .data, display: "MB", factorToBase: 1_048_576.0),
        "gb": LinearUnit(dimension: .data, display: "GB", factorToBase: 1_073_741_824.0),
        "tb": LinearUnit(dimension: .data, display: "TB", factorToBase: 1_099_511_627_776.0),

        // Time (base: seconds)
        "ms": LinearUnit(dimension: .time, display: "ms", factorToBase: 0.001),
        "s": LinearUnit(dimension: .time, display: "s", factorToBase: 1.0),
        "sec": LinearUnit(dimension: .time, display: "s", factorToBase: 1.0),
        "min": LinearUnit(dimension: .time, display: "min", factorToBase: 60.0),
        "mins": LinearUnit(dimension: .time, display: "min", factorToBase: 60.0),
        "h": LinearUnit(dimension: .time, display: "h", factorToBase: 3600.0),
        "hr": LinearUnit(dimension: .time, display: "h", factorToBase: 3600.0),
        "hrs": LinearUnit(dimension: .time, display: "h", factorToBase: 3600.0),
        "hour": LinearUnit(dimension: .time, display: "h", factorToBase: 3600.0),
        "hours": LinearUnit(dimension: .time, display: "h", factorToBase: 3600.0),
        "d": LinearUnit(dimension: .time, display: "d", factorToBase: 86_400.0),
        "day": LinearUnit(dimension: .time, display: "d", factorToBase: 86_400.0),
        "days": LinearUnit(dimension: .time, display: "d", factorToBase: 86_400.0),

        // Speed (base: m/s)
        "mps": LinearUnit(dimension: .speed, display: "m/s", factorToBase: 1.0),
        "kmh": LinearUnit(dimension: .speed, display: "km/h", factorToBase: 1.0 / 3.6),
        "kph": LinearUnit(dimension: .speed, display: "km/h", factorToBase: 1.0 / 3.6),
        "mph": LinearUnit(dimension: .speed, display: "mph", factorToBase: 0.44704),
        "knots": LinearUnit(dimension: .speed, display: "kn", factorToBase: 0.514444),

        // Volume (base: ml)
        "ml": LinearUnit(dimension: .volume, display: "mL", factorToBase: 1.0),
        "l": LinearUnit(dimension: .volume, display: "L", factorToBase: 1000.0),
        "gal": LinearUnit(dimension: .volume, display: "gal", factorToBase: 3785.411784),
        "cup": LinearUnit(dimension: .volume, display: "cup", factorToBase: 236.5882365),
        "cups": LinearUnit(dimension: .volume, display: "cup", factorToBase: 236.5882365),
        "floz": LinearUnit(dimension: .volume, display: "fl oz", factorToBase: 29.5735295625)
    ]

    private static let tempAliases: [String: (key: String, display: String)] = [
        "c": ("c", "°C"), "celsius": ("c", "°C"),
        "f": ("f", "°F"), "fahrenheit": ("f", "°F"),
        "k": ("k", "K"), "kelvin": ("k", "K")
    ]

    private static func evaluateUnitConversion(_ input: String) -> CalculationResult? {
        let pattern = #"^\s*([+-]?\d+(?:\.\d+)?)\s*([a-zA-Z]+)\s+(?:to|in|->)\s+([a-zA-Z]+)\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: input, range: NSRange(input.startIndex..., in: input)),
              let valRange = Range(match.range(at: 1), in: input),
              let fromRange = Range(match.range(at: 2), in: input),
              let toRange = Range(match.range(at: 3), in: input),
              let value = Double(input[valRange]) else {
            return nil
        }

        let fromKey = input[fromRange].lowercased()
        let toKey = input[toRange].lowercased()

        if let tFrom = tempAliases[fromKey], let tTo = tempAliases[toKey] {
            let celsius: Double
            switch tFrom.key {
            case "c": celsius = value
            case "f": celsius = (value - 32.0) * 5.0 / 9.0
            default: celsius = value - 273.15
            }
            let converted: Double
            switch tTo.key {
            case "c": converted = celsius
            case "f": converted = celsius * 9.0 / 5.0 + 32.0
            default: converted = celsius + 273.15
            }
            return CalculationResult(
                expression: input,
                formattedValue: "\(formatNumber(converted)) \(tTo.display)",
                categoryLabel: "Temp"
            )
        }

        guard let uFrom = unitTable[fromKey],
              let uTo = unitTable[toKey],
              uFrom.dimension == uTo.dimension else {
            return nil
        }

        let baseValue = value * uFrom.factorToBase
        let converted = baseValue / uTo.factorToBase
        return CalculationResult(
            expression: input,
            formattedValue: "\(formatNumber(converted)) \(uTo.display)",
            categoryLabel: "Convert"
        )
    }

    // MARK: - Safe Recursive-Descent Arithmetic Parser

    private static func evaluateArithmetic(_ input: String) -> Double? {
        let tokens = tokenize(input)
        guard !tokens.isEmpty else { return nil }
        var parser = ArithmeticParser(tokens: tokens)
        guard let value = parser.parseExpression(), parser.isAtEnd, value.isFinite else {
            return nil
        }
        return value
    }

    private enum Token {
        case number(Double)
        case op(Character)
        case lparen
        case rparen
    }

    private static func tokenize(_ input: String) -> [Token] {
        let normalized = input
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: ",", with: "")

        var tokens: [Token] = []
        let chars = Array(normalized)
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if ch.isWhitespace {
                i += 1
                continue
            }
            if ch.isNumber || ch == "." {
                let start = i
                var dotSeen = ch == "."
                i += 1
                while i < chars.count {
                    let c = chars[i]
                    if c.isNumber {
                        i += 1
                    } else if c == "." && !dotSeen {
                        dotSeen = true
                        i += 1
                    } else {
                        break
                    }
                }
                let numStr = String(chars[start..<i])
                guard let val = Double(numStr) else { return [] }
                tokens.append(.number(val))
                continue
            }
            if ch.isLetter {
                let start = i
                while i < chars.count && chars[i].isLetter { i += 1 }
                let ident = String(chars[start..<i]).lowercased()
                if ident == "pi" {
                    tokens.append(.number(Double.pi))
                } else if ident == "e" {
                    tokens.append(.number(M_E))
                } else {
                    return []
                }
                continue
            }
            if "+-*/^%".contains(ch) {
                tokens.append(.op(ch))
                i += 1
                continue
            }
            if ch == "(" {
                tokens.append(.lparen)
                i += 1
                continue
            }
            if ch == ")" {
                tokens.append(.rparen)
                i += 1
                continue
            }
            return []
        }

        return tokens
    }

    private struct ArithmeticParser {
        let tokens: [Token]
        var index: Int = 0

        var isAtEnd: Bool { index >= tokens.count }

        mutating func parseExpression() -> Double? {
            guard var lhs = parseTerm() else { return nil }
            while index < tokens.count, case .op(let op) = tokens[index], op == "+" || op == "-" {
                index += 1
                guard let rhs = parseTerm() else { return nil }
                lhs = op == "+" ? lhs + rhs : lhs - rhs
            }
            return lhs
        }

        mutating func parseTerm() -> Double? {
            guard var lhs = parsePower() else { return nil }
            while index < tokens.count, case .op(let op) = tokens[index], op == "*" || op == "/" || op == "%" {
                index += 1
                guard let rhs = parsePower() else { return nil }
                if op == "*" {
                    lhs *= rhs
                } else if op == "/" {
                    guard rhs != 0 else { return nil }
                    lhs /= rhs
                } else {
                    guard rhs != 0 else { return nil }
                    lhs = lhs.truncatingRemainder(dividingBy: rhs)
                }
            }
            return lhs
        }

        mutating func parsePower() -> Double? {
            guard var base = parseUnary() else { return nil }
            if index < tokens.count, case .op("^") = tokens[index] {
                index += 1
                guard let exp = parsePower() else { return nil }
                base = pow(base, exp)
            }
            return base
        }

        mutating func parseUnary() -> Double? {
            if index < tokens.count, case .op(let op) = tokens[index], op == "+" || op == "-" {
                index += 1
                guard let val = parseUnary() else { return nil }
                return op == "-" ? -val : val
            }
            return parsePrimary()
        }

        mutating func parsePrimary() -> Double? {
            guard index < tokens.count else { return nil }
            switch tokens[index] {
            case .number(let n):
                index += 1
                return n
            case .lparen:
                index += 1
                guard let inner = parseExpression(),
                      index < tokens.count,
                      case .rparen = tokens[index] else {
                    return nil
                }
                index += 1
                return inner
            default:
                return nil
            }
        }
    }

    public static func formatNumber(_ value: Double) -> String {
        if abs(value - value.rounded()) < 1e-9 && abs(value) < 1e12 {
            return String(Int64(value.rounded()))
        }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 4
        formatter.minimumFractionDigits = 0
        formatter.usesGroupingSeparator = false
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.4f", value)
    }
}

@MainActor
@Observable
public final class MiniCalculatorStore {
    public var query: String = ""
    public private(set) var history: [CalculationResult] = []
    public var didCopyBanner: Bool = false

    public init() {}

    public var liveResult: CalculationResult? {
        MiniCalculatorEngine.evaluate(query)
    }

    public func commitCurrentResult() {
        guard let res = liveResult else { return }
        history.removeAll { $0.expression == res.expression }
        history.insert(res, at: 0)
        if history.count > 6 {
            history.removeLast(history.count - 6)
        }
    }
}
