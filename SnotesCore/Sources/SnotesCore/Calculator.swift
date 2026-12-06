import Expression
import Foundation

/// Evaluates arithmetic in text, such as "(1280 * 0.15) + 12".
public enum Calculator {
    /// Functions and constants beyond the ones Expression has. Unit
    /// conversions can be added here, as functions of one number.
    private static func makeSymbols() -> [NumericExpression.Symbol: NumericExpression.SymbolEvaluator] {
        var symbols: [NumericExpression.Symbol: NumericExpression.SymbolEvaluator] = [:]
        symbols[.variable("e")] = { _ in M_E }
        symbols[.infix("^")] = { pow($0[0], $0[1]) }
        let functions: [String: (Double) -> Double] = [
            "ln": log, "log10": log10, "log2": log2, "exp": exp,
            "sinh": sinh, "cosh": cosh, "tanh": tanh, "trunc": trunc,
            "rad": { $0 * .pi / 180 }, "deg": { $0 * 180 / .pi },
        ]
        for (name, function) in functions {
            symbols[.function(name, arity: 1)] = { function($0[0]) }
        }
        return symbols
    }

    /// The value of `input`, written for a note, or nil if it is not an
    /// expression that has one. A lone number is not: there is nothing to
    /// evaluate. A "=" at the end is allowed, as after a sum on paper.
    public static func evaluate(_ input: String) -> String? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasSuffix("=") { text.removeLast() }
        text = text
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: "\n", with: " ")
        guard !text.isEmpty else { return nil }
        let parsed = NumericExpression.parse(text)
        guard parsed.error == nil, !parsed.symbols.isEmpty else { return nil }
        let symbols = makeSymbols()
        let expression = NumericExpression(parsed, pureSymbols: { symbols[$0] })
        guard let value = try? expression.evaluate(), value.isFinite else { return nil }
        return format(value)
    }

    /// 12 significant digits, so that 0.1 + 0.2 is 0.3; whole numbers have no
    /// fraction, and very large or small ones an exponent.
    static func format(_ value: Double) -> String {
        if value == 0 { return "0" }
        let magnitude = abs(value)
        if magnitude >= 1e15 || magnitude < 1e-6 {
            var text = String(format: "%.11e", value)
            if let e = text.firstIndex(of: "e") {
                var mantissa = String(text[..<e])
                while mantissa.hasSuffix("0") { mantissa.removeLast() }
                if mantissa.hasSuffix(".") { mantissa.removeLast() }
                text = mantissa + "e" + String(Int(text[text.index(after: e)...])!)
            }
            return text
        }
        let digits = max(0, 11 - Int(floor(log10(magnitude))))
        var text = String(format: "%.\(min(digits, 20))f", value)
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        return text == "-0" ? "0" : text
    }
}
