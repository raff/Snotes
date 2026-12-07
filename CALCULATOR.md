# Calculator

Snotes works out sums and dates in your notes. Select an expression, or put the
cursor on its line, and press ⌃⌘= (Edit > Evaluate Selection): ` = result` is
written after it. The Encode/Decode window (⌃⌘E) shows the same value as
"Result" while you type. A trailing `=` is ignored, so `10 / 4 =` works.
Nothing leaves your Mac.

The calculator is [Expression](https://github.com/nicklockwood/Expression) with
`AnyExpression`, kept in `SnotesCore/Sources/Expression` and updated for
Swift 6. The extra functions are in `Calculator.swift` and
`CalculatorDates.swift`.

## Numbers

| | |
|---|---|
| Operators | `+ - * / %`, `^` for power (`2 ^ 3 ^ 2` is 64), parentheses; `×`, `÷` and `−` are accepted |
| Constants | `pi`, `e` |
| Functions | `sqrt abs floor ceil round trunc`, `min max` (two or more values), `mod pow atan2` |
| Trigonometry | `sin cos tan asin acos atan sinh cosh tanh`; `rad(x)` and `deg(x)` convert degrees |
| Logarithms | `ln` and `log` (both natural), `log10`, `log2`, `exp` |
| Comparison | `== != < <= > >=` give 1 or 0; `&& || !`, `true`, `false` and `a ? b : c` also work |

Results have up to 12 significant digits, so `0.1 + 0.2` is `0.3`. Very large
and small numbers use an exponent (`1e20`). A lone number, or anything that
cannot be worked out (`1 / 0`, `sqrt(-1)`), gives no result.

## Text

Text goes in quotes, single or double. `+` joins text, and a number or a date
joined to text is written out: `"Due " + (today() + 7)` is `Due 2026-12-13`.

## Dates

`today()` is the current date, without a time. `now()` is the current date and
time. They are dates, not text, so they can be added, subtracted and compared.

| Expression | Result |
|---|---|
| `today()` | `2026-12-06` |
| `now()` | `14:05` (a time on today's date shows only the time) |
| `today() + 7`, `today() - 7` | the date a week later or earlier |
| `now() + 0.5` | half a day later: `2026-12-07 02:05` |
| `date("2026-12-25") - today()` | `19`, the days between; fractions of a day when a time is involved |
| `today() < date("2026-12-25")` | `1` |
| `fmt(today() + 7, "EEE d MMM")` | `Sun 13 Dec` |
| `today("dd/MM/yyyy")`, `now("HH:mm:ss.SSS")` | the date or time as text |
| `epoch(now())` | seconds since 1970 (a number) |
| `epochms(now())` | milliseconds since 1970 (a number) |
| `date(1796000000)` | the date of an epoch in seconds |

- `date("yyyy-MM-dd")` or `date("yyyy-MM-dd HH:mm")` makes a date.
- Formats are [Unicode date patterns](https://www.unicode.org/reports/tr35/tr35-dates.html#Date_Field_Symbol_Table):
  `yyyy MM dd HH mm ss`, `SSS` for milliseconds, `EEEE` for the weekday, `MMMM`
  for the month name. Names follow your region settings.
- Dates are in your time zone, and `today()` is midnight: use `now()` when the
  time matters.
- A date does not turn into a number by itself, so `today() * 2` gives no
  result; use `epoch()` for that.

## Adding functions

Add them in `Calculator.makeSymbols` (a function of numbers) or
`CalculatorDates.symbols` (dates and text). Unit conversions are on the
[roadmap](ROADMAP.md).
