import Foundation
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

    // 2026-12-06 14:05:09 in the current time zone.
    private static let moment = Calendar.current.date(
        from: DateComponents(year: 2026, month: 12, day: 6, hour: 14, minute: 5, second: 9))!

    @Test(arguments: [
        ("today()", "2026-12-06"),
        ("now()", "14:05"),
        ("today() =", "2026-12-06"),
        ("now(\"HH:mm:ss\")", "14:05:09"),
        ("today('dd/MM/yyyy')", "06/12/2026"),
        ("now( \"yyyy-MM-dd HH:mm\" )", "2026-12-06 14:05"),
    ])
    func formatsTheDate(input: String, expected: String) {
        #expect(Calculator.evaluate(input, now: Self.moment) == expected)
    }

    @Test(arguments: [
        ("\"Due \" + today(\"d/M\")", "Due 6/12"),
        ("\"a\" + \"b\"", "ab"),
        ("fmt(now(), \"HH:mm\") == \"14:05\"", "1"),
        ("1 < 2", "1"),
    ])
    func combinesWithOtherValues(input: String, expected: String) {
        #expect(Calculator.evaluate(input, now: Self.moment) == expected)
    }

    @Test(arguments: [
        ("today() + 7", "2026-12-13"),
        ("7 + today()", "2026-12-13"),
        ("today() - 7", "2026-11-29"),
        ("today() + 30", "2027-01-05"),
        ("now() + 1", "2026-12-07 14:05"),
        ("now() + 0.5", "2026-12-07 02:05"),
        ("date(\"2026-12-25\") - today()", "19"),
        ("today() - date(\"2026-01-01\")", "339"),
        ("now() - today()", "0.586909722222"),
        ("date(\"2026-12-25 09:30\")", "2026-12-25 09:30"),
        ("fmt(today() + 7, \"EEE d MMM\")", "Sun 13 Dec"),
        ("fmt(date(\"2026-12-25\"), \"yyyy\")", "2026"),
        ("\"Due \" + (today() + 7)", "Due 2026-12-13"),
        ("today() < today() + 1", "1"),
        ("today() == date(\"2026-12-06\")", "1"),
        ("today() != date(\"2026-12-06\")", "0"),
        ("today() < now() ? 1 : 2", "1"),
    ])
    func datesHaveArithmetic(input: String, expected: String) {
        #expect(Calculator.evaluate(input, now: Self.moment) == expected)
    }

    @Test func epochs() throws {
        let seconds = Self.moment.timeIntervalSince1970
        #expect(Calculator.evaluate("epoch(now())", now: Self.moment) == String(Int(seconds)))
        #expect(Calculator.evaluate("epochms(now())", now: Self.moment) == String(Int(seconds * 1000)))
        let midnight = Calendar.current.startOfDay(for: Self.moment).timeIntervalSince1970
        #expect(Calculator.evaluate("epoch(today())", now: Self.moment) == String(Int(midnight)))
        #expect(Calculator.evaluate("epoch(today() + 1) - epoch(today())", now: Self.moment) == "86400")
        #expect(Calculator.evaluate("epoch(date(0))", now: Self.moment) == "0")
        #expect(Calculator.evaluate("epoch(date(1796000000))", now: Self.moment) == "1796000000")
        #expect(Calculator.evaluate("epoch(now(), 3)", now: Self.moment) == nil)
        #expect(Calculator.evaluate("epoch(5)", now: Self.moment) == nil)
    }

    @Test(arguments: ["today() * 2", "today() + today()", "today() - \"a\"", "date(\"nonsense\")", "date(today())", "fmt(5, \"yyyy\")"])
    func datesRefuseNonsense(input: String) {
        #expect(Calculator.evaluate(input, now: Self.moment) == nil)
    }

    @Test func theFormatMustBeText() {
        #expect(Calculator.evaluate("today(3)", now: Self.moment) == nil)
    }
}
