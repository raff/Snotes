import Foundation

/// An encoding that text can be decoded from, or into.
public enum TextCoding: String, CaseIterable, Identifiable, Sendable {
    case jwt, base64, base64URL, url, unicodeEscapes, hex
    /// What an epoch timestamp decodes to.
    case localDate, utcDate
    /// What a date converts to.
    case epochSeconds, epochMilliseconds
    /// JSON laid out over several lines, or on one.
    case json, minifiedJSON
    /// A whole number written in each base.
    case numberBases

    public var id: Self { self }

    public var name: String {
        switch self {
        case .jwt: "JWT"
        case .base64: "Base64"
        case .base64URL: "Base64 (URL-safe)"
        case .url: "URL"
        case .unicodeEscapes: "Unicode Escapes"
        case .hex: "Hex"
        case .localDate: "Date (Local)"
        case .utcDate: "Date (UTC)"
        case .epochSeconds: "Epoch Seconds"
        case .epochMilliseconds: "Epoch Milliseconds"
        case .json: "JSON"
        case .minifiedJSON: "JSON on One Line"
        case .numberBases: "Number Bases"
        }
    }

    /// A signature cannot be made, so there is no encoding into a JWT.
    public static let forEncoding: [TextCoding] = [.base64, .base64URL, .url, .unicodeEscapes, .hex]

    /// What only some text converts to: JSON to one line; a date to
    /// milliseconds if its time has a fraction of a second, else to seconds.
    public static func conversion(for text: String) -> TextCoding? {
        if JSONText.format(text, indented: false) != nil { return .minifiedJSON }
        return Timestamp.date(from: text, timeZone: .gmt).map { $0.hasFraction ? .epochMilliseconds : .epochSeconds }
    }

    /// - Parameter timeZone: for a date that does not name its own.
    public func encode(_ text: String, timeZone: TimeZone = .current) -> String? {
        let data = Data(text.utf8)
        switch self {
        case .jwt, .localDate, .utcDate, .json, .numberBases:
            return nil
        case .minifiedJSON:
            return JSONText.format(text, indented: false)
        case .epochSeconds:
            return Timestamp.date(from: text, timeZone: timeZone)
                .map { String(Int64($0.date.timeIntervalSince1970.rounded(.down))) }
        case .epochMilliseconds:
            return Timestamp.date(from: text, timeZone: timeZone)
                .map { String(Int64(($0.date.timeIntervalSince1970 * 1000).rounded())) }
        case .base64:
            return data.base64EncodedString()
        case .base64URL:
            return data.base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        case .url:
            // Only the characters that are safe anywhere in an address are kept.
            let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
            return text.addingPercentEncoding(withAllowedCharacters: safe)
        case .unicodeEscapes:
            // As in JSON, source code and the like: printable ASCII stays, and
            // anything else is written as its UTF-16 units.
            return text.utf16.map { unit in
                (0x20...0x7E).contains(unit) || unit == 0x0A
                    ? String(UnicodeScalar(UInt8(unit)))
                    : String(format: "\\u%04x", unit)
            }.joined()
        case .hex:
            return data.map { String(format: "%02x", $0) }.joined()
        }
    }
}

/// What some text turned out to be when decoded one way.
public struct Decoding: Identifiable, Sendable, Equatable {
    public let coding: TextCoding
    public let data: Data
    /// The data as text; nil if it is not text.
    public let text: String?

    public var id: TextCoding { coding }

    init(_ coding: TextCoding, _ data: Data) {
        self.coding = coding
        self.data = data
        text = Self.readableText(data)
    }

    private static func readableText(_ data: Data) -> String? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let isBinary = text.unicodeScalars.contains {
            $0.properties.generalCategory == .control && !"\n\r\t".unicodeScalars.contains($0)
        }
        return isBinary ? nil : text
    }

    /// Every way `input` can be decoded, the likeliest first: what it plainly
    /// is (a timestamp, a number, a JWT, JSON), then those that give text, then
    /// those that give other bytes.
    public static func all(of input: String, timeZone: TimeZone = .current) -> [Decoding] {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var found: [Decoding] = []
        if let claims = jwt(trimmed) { found.append(Decoding(.jwt, Data(claims.utf8))) }
        // Hex digits are also Base64 letters, so hex is tried first. A date's
        // digits would pass for hex too.
        if Timestamp.date(from: trimmed, timeZone: timeZone) == nil, let data = hex(trimmed) { found.append(Decoding(.hex, data)) }
        // Digits alone are a number, not Base64.
        if !trimmed.allSatisfy(\.isNumber), let data = base64(trimmed) {
            let isURLSafe = trimmed.contains("-") || trimmed.contains("_")
            found.append(Decoding(isURLSafe ? .base64URL : .base64, data))
        }
        if let data = percentDecoded(trimmed) { found.append(Decoding(.url, data)) }
        if let text = unescaped(input) { found.append(Decoding(.unicodeEscapes, Data(text.utf8))) }
        // A number is most likely a time, whatever else its digits could be.
        var dates: [Decoding] = []
        if let (date, hasMilliseconds) = Timestamp.date(fromEpoch: trimmed) {
            for (coding, zone) in [(TextCoding.localDate, timeZone), (.utcDate, .gmt)] {
                let text = Timestamp.text(of: date, in: zone, milliseconds: hasMilliseconds)
                dates.append(Decoding(coding, Data(text.utf8)))
            }
        }
        var plain = dates
        if let bases = NumberText.bases(of: trimmed) {
            plain.append(Decoding(.numberBases, Data(bases.utf8)))
        }
        plain += found.filter { $0.coding == .jwt }
        if let json = JSONText.format(trimmed, indented: true) {
            plain.append(Decoding(.json, Data(json.utf8)))
        }
        let others = found.filter { $0.coding != .jwt }
        return plain + others.filter { $0.text != nil } + others.filter { $0.text == nil }
    }

    /// The one to show first, or nil if none is convincing: short words are
    /// often valid Base64 that decodes to junk.
    public static func likeliest(of decodings: [Decoding], for input: String) -> Decoding? {
        if let first = decodings.first, first.text != nil { return first }
        // A long run that decodes is probably meant to, even if not to text.
        return input.trimmingCharacters(in: .whitespacesAndNewlines).count >= 24 ? decodings.first : nil
    }

    // MARK: Decoders

    /// Standard or URL-safe, with or without padding, over any number of lines.
    private static func base64(_ input: String) -> Data? {
        var text = input.filter { !$0.isWhitespace }
        let isStandard = text.contains("+") || text.contains("/")
        let isURLSafe = text.contains("-") || text.contains("_")
        guard !(isStandard && isURLSafe) else { return nil }
        text = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while text.hasSuffix("=") { text.removeLast() }
        guard text.count >= 2, text.count % 4 != 1 else { return nil }
        text += String(repeating: "=", count: (4 - text.count % 4) % 4)
        return Data(base64Encoded: text)
    }

    /// Pairs of digits, which may be set apart by spaces, colons, dashes or
    /// commas, or each written as "0x41" or "\x41".
    private static func hex(_ input: String) -> Data? {
        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":-,"))
        let groups = input
            .replacingOccurrences(of: "\\x", with: " ")
            .replacingOccurrences(of: "0x", with: " ")
            .components(separatedBy: separators)
            .filter { !$0.isEmpty }
        var data = Data()
        for group in groups {
            guard group.count % 2 == 0, group.allSatisfy(\.isHexDigit) else { return nil }
            var rest = Substring(group)
            while !rest.isEmpty {
                guard let byte = UInt8(rest.prefix(2), radix: 16) else { return nil }
                data.append(byte)
                rest = rest.dropFirst(2)
            }
        }
        return data.isEmpty ? nil : data
    }

    /// Nil unless there is a "%41" to decode. A "+" is a space in what looks
    /// like a query string.
    private static func percentDecoded(_ input: String) -> Data? {
        guard input.range(of: "%[0-9A-Fa-f]{2}", options: .regularExpression) != nil else { return nil }
        var bytes: [UInt8] = []
        let source = Array(input.utf8)
        let isQuery = input.contains("=") && !input.contains(where: \.isWhitespace)
        var i = 0
        while i < source.count {
            if source[i] == UInt8(ascii: "%"), i + 2 < source.count,
               let byte = UInt8(String(decoding: source[(i + 1)...(i + 2)], as: UTF8.self), radix: 16) {
                bytes.append(byte)
                i += 3
            } else {
                bytes.append(isQuery && source[i] == UInt8(ascii: "+") ? UInt8(ascii: " ") : source[i])
                i += 1
            }
        }
        return Data(bytes)
    }

    /// "\u00e9", "\u{1F600}" and "\U0001F600". Everything else is kept.
    private static func unescaped(_ input: String) -> String? {
        let pattern = /\\u\{([0-9A-Fa-f]{1,6})\}|\\U([0-9A-Fa-f]{8})|\\u([0-9A-Fa-f]{4})/
        let matches = input.matches(of: pattern)
        guard !matches.isEmpty else { return nil }
        // Collected as UTF-16, so that the two halves of a pair join up.
        var units: [UInt16] = []
        var end = input.startIndex
        for match in matches {
            units += input[end..<match.range.lowerBound].utf16
            end = match.range.upperBound
            if let short = match.output.3 {
                units.append(UInt16(short, radix: 16)!)
            } else if let digits = match.output.1 ?? match.output.2,
                      let value = UInt32(digits, radix: 16), let scalar = Unicode.Scalar(value) {
                units += String(Character(scalar)).utf16
            } else {
                units += input[match.range].utf16
            }
        }
        units += input[end...].utf16
        return String(decoding: units, as: UTF16.self)
    }

    /// The header and claims of a token, as formatted JSON, with its times as
    /// dates. The signature is not checked.
    private static func jwt(_ input: String) -> String? {
        let token = input.hasPrefix("Bearer ") ? String(input.dropFirst(7)) : input
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let header = object(String(parts[0])),
              let payload = object(String(parts[1])),
              let headerText = pretty(header), let payloadText = pretty(payload)
        else { return nil }
        var result = "Header\n\(headerText)\n\nPayload\n\(payloadText)\n"
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withSpaceBetweenDateAndTime]
        let dates = ["iat", "nbf", "exp"].compactMap { claim -> String? in
            guard let seconds = (payload[claim] as? NSNumber)?.doubleValue else { return nil }
            return "\(claim)  \(formatter.string(from: Date(timeIntervalSince1970: seconds)))"
        }
        if !dates.isEmpty { result += "\nDates (UTC)\n\(dates.joined(separator: "\n"))\n" }
        return result + "\nThe signature was not checked.\n"
    }

    private static func object(_ part: String) -> [String: Any]? {
        base64(part).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    private static func pretty(_ object: [String: Any]) -> String? {
        (try? JSONSerialization.data(
            withJSONObject: object,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )).map { String(decoding: $0, as: UTF8.self) }
    }
}

/// JSON with its spacing changed and nothing else: keys keep their order, and
/// numbers and strings stay as written.
private enum JSONText {
    /// Nil unless `input` is a JSON object or array.
    static func format(_ input: String, indented: Bool) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("{") || text.hasPrefix("["),
              (try? JSONSerialization.jsonObject(with: Data(text.utf8))) != nil
        else { return nil }
        var result = ""
        var depth = 0
        var inString = false
        var isEscaped = false
        /// Just after "{" or "[", where an empty one closes at once.
        var isOpening = false
        func newLine() {
            if indented { result += "\n" + String(repeating: "  ", count: depth) }
        }
        for character in text.unicodeScalars {
            if inString {
                result.unicodeScalars.append(character)
                if isEscaped { isEscaped = false }
                else if character == "\\" { isEscaped = true }
                else if character == "\"" { inString = false }
                continue
            }
            if " \t\r\n".unicodeScalars.contains(character) { continue }
            let closes = character == "}" || character == "]"
            if closes {
                // The system's parser lets a trailing comma pass.
                if result.unicodeScalars.reversed().first(where: { $0 != " " && $0 != "\n" }) == "," { return nil }
                depth -= 1
                if !isOpening { newLine() }
            } else if isOpening {
                newLine()
            }
            isOpening = character == "{" || character == "["
            result.unicodeScalars.append(character)
            switch character {
            case "{", "[": depth += 1
            case ",": newLine()
            case ":" where indented: result += " "
            case "\"": inString = true
            default: break
            }
        }
        return result
    }
}

private enum NumberText {
    /// A whole number, up to 64 bits, written in decimal, or with "0x", "0o"
    /// or "0b" in front; "_" may set its digits apart.
    static func bases(of input: String) -> String? {
        let text = input.lowercased()
        let radix = ["0x": 16, "0o": 8, "0b": 2][String(text.prefix(2))]
        let digits = (radix == nil ? text : String(text.dropFirst(2))).replacingOccurrences(of: "_", with: "")
        // The conversion would also take a sign.
        guard digits.first?.isHexDigit == true, let number = UInt64(digits, radix: radix ?? 10)
        else { return nil }
        return """
        Decimal  \(number)
        Hex      0x\(String(number, radix: 16))
        Octal    0o\(String(number, radix: 8))
        Binary   0b\(String(number, radix: 2))
        """
    }
}

/// Epoch timestamps and the dates they stand for.
private enum Timestamp {
    /// All digits: up to 11 of them are seconds, 12 to 14 milliseconds.
    static func date(fromEpoch text: String) -> (Date, hasMilliseconds: Bool)? {
        guard (1...14).contains(text.count), text.allSatisfy({ $0.isASCII && $0.isNumber }),
              let number = Double(text)
        else { return nil }
        let isMilliseconds = text.count > 11
        return (Date(timeIntervalSince1970: isMilliseconds ? number / 1000 : number), isMilliseconds)
    }

    /// "2026-01-31 16:05:09-08:00", or with "Z" for UTC.
    static func text(of date: Date, in timeZone: TimeZone, milliseconds: Bool) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withSpaceBetweenDateAndTime]
        if milliseconds { formatter.formatOptions.insert(.withFractionalSeconds) }
        formatter.timeZone = timeZone
        return formatter.string(from: date)
    }

    /// Year first, as in ISO 8601: "2026-01-31", optionally with a time
    /// ("T" or a space before it) and a zone ("Z", "UTC" or "+01:00").
    static func date(from input: String, timeZone: TimeZone) -> (date: Date, hasFraction: Bool)? {
        let pattern = /([0-9]{4})-([0-9]{2})-([0-9]{2})(?:[T ]([0-9]{2}):([0-9]{2})(?::([0-9]{2})(?:\.([0-9]+))?)?)?(?: ?(Z|UTC|[+-][0-9]{2}:?[0-9]{2}))?/
        guard let match = input.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: pattern)
        else { return nil }
        let (_, year, month, day, hour, minute, second, fraction, zone) = match.output
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        if let zone {
            let digits = zone.filter(\.isNumber)
            let offset = digits.isEmpty ? 0 : Int(digits.prefix(2))! * 3600 + Int(digits.suffix(2))! * 60
            guard let named = TimeZone(secondsFromGMT: zone.hasPrefix("-") ? -offset : offset) else { return nil }
            calendar.timeZone = named
        }
        let components = DateComponents(
            year: Int(year), month: Int(month), day: Int(day),
            hour: hour.flatMap { Int($0) } ?? 0,
            minute: minute.flatMap { Int($0) } ?? 0,
            second: second.flatMap { Int($0) } ?? 0
        )
        // The calendar would carry "month 13" into the next year.
        guard components.isValidDate(in: calendar), let date = calendar.date(from: components)
        else { return nil }
        return (date.addingTimeInterval(fraction.flatMap { Double("0.\($0)") } ?? 0), fraction != nil)
    }
}

public enum Hexdump {
    /// Sixteen bytes a line: where they are, in hex, and as ASCII. Only the
    /// first `limit` bytes are written out.
    public static func text(of data: Data, limit: Int = 256 * 1024) -> String {
        let bytes = [UInt8](data.prefix(limit))
        let digits = Array("0123456789abcdef")
        var lines: [String] = []
        for start in stride(from: 0, to: bytes.count, by: 16) {
            let row = bytes[start..<min(start + 16, bytes.count)]
            var hex = ""
            var ascii = ""
            for i in 0..<16 {
                if i == 8 { hex += " " }
                if i < row.count {
                    let byte = row[start + i]
                    hex += "\(digits[Int(byte >> 4)])\(digits[Int(byte & 15)]) "
                    ascii.append((0x20...0x7E).contains(byte) ? Character(UnicodeScalar(byte)) : ".")
                } else {
                    hex += "   "
                }
            }
            lines.append(String(format: "%08x  ", start) + hex + " |" + ascii + "|")
        }
        if data.count > limit { lines.append("… \(data.count - limit) more bytes not shown") }
        return lines.joined(separator: "\n")
    }
}
