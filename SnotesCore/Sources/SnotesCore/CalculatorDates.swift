import Expression
import Foundation

/// A date for the calculator: today() has no time of day, now() has one.
/// Adding a number of days moves it; subtracting two gives the days between.
struct NoteDate: Equatable {
    var date: Date
    var hasTime: Bool

    /// "2026-12-06", or "14:05" for a time on the day of `now`, or both.
    func text(relativeTo now: Date) -> String {
        guard hasTime else { return Self.format(date, "yyyy-MM-dd") }
        let sameDay = Calendar.current.isDate(date, inSameDayAs: now)
        return Self.format(date, sameDay ? "HH:mm" : "yyyy-MM-dd HH:mm")
    }

    static func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    func adding(days: Double) -> NoteDate {
        let whole = days.rounded(.towardZero)
        let calendar = Calendar.current
        var moved = calendar.date(byAdding: .day, value: Int(whole), to: date) ?? date
        let fraction = days - whole
        if fraction != 0 { moved = moved.addingTimeInterval(fraction * 86400) }
        return NoteDate(date: moved, hasTime: hasTime || fraction != 0)
    }

    /// Days from `other` to this date: whole days if neither has a time.
    func days(since other: NoteDate) -> Double {
        if !hasTime, !other.hasTime {
            let calendar = Calendar.current
            let days = calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: other.date), to: calendar.startOfDay(for: date)).day
            return Double(days ?? 0)
        }
        return date.timeIntervalSince(other.date) / 86400
    }

    /// "2026-12-25" or "2026-12-25 14:30".
    static func parse(_ text: String) -> NoteDate? {
        for (pattern, hasTime) in [("yyyy-MM-dd", false), ("yyyy-MM-dd HH:mm", true)] {
            let formatter = DateFormatter()
            formatter.dateFormat = pattern
            formatter.isLenient = false
            if let date = formatter.date(from: text.trimmingCharacters(in: .whitespaces)) {
                return NoteDate(date: date, hasTime: hasTime)
            }
        }
        return nil
    }
}

/// The symbols that make dates work. Operators replace Expression's own for
/// every expression, so the ones for numbers and text are here too.
enum CalculatorDates {
    typealias Evaluator = AnyExpression.SymbolEvaluator

    static func symbols(now: Date) -> [AnyExpression.Symbol: Evaluator] {
        var symbols: [AnyExpression.Symbol: Evaluator] = [:]
        let today = NoteDate(date: Calendar.current.startOfDay(for: now), hasTime: false)
        let current = NoteDate(date: now, hasTime: true)

        // today() and now() are dates; with a format they are already text.
        for (name, value) in [("today", today), ("now", current)] {
            symbols[.function(name, arity: 0)] = { _ in value }
            symbols[.function(name, arity: 1)] = { args in
                NoteDate.format(value.date, try text(args[0], "\(name)() takes a format in quotes"))
            }
        }
        symbols[.function("date", arity: 1)] = { args in
            if let seconds = args[0] as? NSNumber {
                return NoteDate(date: Date(timeIntervalSince1970: seconds.doubleValue), hasTime: true)
            }
            guard let date = NoteDate.parse(try text(args[0], "date() takes a date in quotes")) else {
                throw Expression.Error.message("Not a date: use yyyy-MM-dd")
            }
            return date
        }
        // epoch(d) is whole seconds since 1970, epochms(d) milliseconds.
        symbols[.function("epoch", arity: 1)] = { args in
            try date(args[0], "epoch()").date.timeIntervalSince1970.rounded(.down)
        }
        symbols[.function("epochms", arity: 1)] = { args in
            (try date(args[0], "epochms()").date.timeIntervalSince1970 * 1000).rounded(.down)
        }
        symbols[.function("fmt", arity: 2)] = { args in
            guard let date = args[0] as? NoteDate else { throw Expression.Error.message("fmt() takes a date") }
            return NoteDate.format(date.date, try text(args[1], "fmt() takes a format in quotes"))
        }

        symbols[.infix("+")] = { args in
            switch (args[0], args[1]) {
            case let (date as NoteDate, days as NSNumber): return date.adding(days: days.doubleValue)
            case let (days as NSNumber, date as NoteDate): return date.adding(days: days.doubleValue)
            case let (lhs as NSNumber, rhs as NSNumber): return lhs.doubleValue + rhs.doubleValue
            case let (lhs, rhs):
                guard let lhs = string(lhs, now), let rhs = string(rhs, now), lhs.isText || rhs.isText else {
                    throw Expression.Error.message("Cannot add these")
                }
                return lhs.value + rhs.value
            }
        }
        symbols[.infix("-")] = { args in
            switch (args[0], args[1]) {
            case let (date as NoteDate, days as NSNumber): return date.adding(days: -days.doubleValue)
            case let (lhs as NoteDate, rhs as NoteDate): return lhs.days(since: rhs)
            case let (lhs as NSNumber, rhs as NSNumber): return lhs.doubleValue - rhs.doubleValue
            default: throw Expression.Error.message("Cannot subtract these")
            }
        }
        let comparisons: [String: (Double, Double) -> Bool] = [
            "<": (<), ">": (>), "<=": (<=), ">=": (>=),
        ]
        for (name, compare) in comparisons {
            symbols[.infix(name)] = { args in
                switch (args[0], args[1]) {
                case let (lhs as NoteDate, rhs as NoteDate):
                    return compare(lhs.date.timeIntervalSinceReferenceDate, rhs.date.timeIntervalSinceReferenceDate)
                case let (lhs as NSNumber, rhs as NSNumber): return compare(lhs.doubleValue, rhs.doubleValue)
                default: throw Expression.Error.message("Cannot compare these")
                }
            }
        }
        symbols[.infix("==")] = { args in equal(args[0], args[1]) }
        symbols[.infix("!=")] = { args in !equal(args[0], args[1]) }
        return symbols
    }

    private static func date(_ value: Any, _ name: String) throws -> NoteDate {
        guard let date = value as? NoteDate else { throw Expression.Error.message("\(name) takes a date") }
        return date
    }

    private static func text(_ value: Any, _ message: String) throws -> String {
        guard let string = value as? String else { throw Expression.Error.message(message) }
        return string
    }

    /// A value as text for joining: whether it was text, and what it reads as.
    private static func string(_ value: Any, _ now: Date) -> (value: String, isText: Bool)? {
        switch value {
        case let string as String: return (string, true)
        case let string as Substring: return (String(string), true)
        case let date as NoteDate: return (date.text(relativeTo: now), false)
        case let number as NSNumber: return (Calculator.format(number.doubleValue), false)
        default: return nil
        }
    }

    private static func equal(_ lhs: Any, _ rhs: Any) -> Bool {
        switch (lhs, rhs) {
        case let (lhs as NoteDate, rhs as NoteDate): return lhs.date == rhs.date
        case let (lhs as NSNumber, rhs as NSNumber): return lhs.doubleValue == rhs.doubleValue
        case let (lhs as String, rhs as String): return lhs == rhs
        default: return false
        }
    }
}
