import Testing
@testable import SnotesCore

struct CalculatorTests {
    @Test(arguments: [
        ("2+2", "4"),
        ("(1280*0.15)+12", "204"),
        ("0.1 + 0.2", "0.3"),
        ("2^10", "1024"),
        ("2 ^ 3 ^ 2", "64"),
        ("10 / 4 =", "2.5"),
        ("7 × 6", "42"),
        ("sqrt(16) + pi - pi", "4"),
        ("pi", "3.14159265359"),
        ("1/3", "0.333333333333"),
        ("-5 % 3", "-2"),
        ("1e3 * 1e3", "1000000"),
        ("10^20", "1e20"),
        ("1 / 4000000", "2.5e-7"),
        ("1 +\n2", "3"),
        ("min(3, 1, 2) * ln(e)", "1"),
    ])
    func evaluates(input: String, expected: String) {
        #expect(Calculator.evaluate(input) == expected)
    }

    @Test(arguments: ["", "  ", "42", "hello", "hello world", "1 +", "1 / 0", "sqrt(-1)", "foo(2)", "(1", "="])
    func isNotAnExpression(input: String) {
        #expect(Calculator.evaluate(input) == nil)
    }
}
