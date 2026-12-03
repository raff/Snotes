import Foundation
import Testing
@testable import SnotesCore

struct TextCodingTests {
    private func likeliest(_ input: String) -> Decoding? {
        Decoding.likeliest(of: Decoding.all(of: input), for: input)
    }

    @Test(arguments: [
        ("aGVsbG8gd29ybGQ=", TextCoding.base64, "hello world"),
        ("aGVsbG8gd29ybGQ", .base64, "hello world"),
        ("aGVsbG8g\nd29ybGQ=\n", .base64, "hello world"),
        ("PDw_Pz8-Pg", .base64URL, "<<???>>"),
        ("68656c6c6f", .hex, "hello"),
        ("68:65:6c:6c:6f", .hex, "hello"),
        ("0x68, 0x69", .hex, "hi"),
        (#"\x68\x69"#, .hex, "hi"),
        ("a%20b%2Fc", .url, "a b/c"),
        ("q=a+b%26c", .url, "q=a b&c"),
        (#"caf\u00e9"#, .unicodeEscapes, "café"),
        (#"\ud83d\ude00 \u{1F600} \U0001F600"#, .unicodeEscapes, "😀 😀 😀"),
    ])
    func decodes(input: String, coding: TextCoding, expected: String) {
        let found = likeliest(input)
        #expect(found?.coding == coding)
        #expect(found?.text == expected)
    }

    @Test(arguments: ["test", "hello world!", "", "   "])
    func ordinaryWordsAreNotPreselected(input: String) {
        #expect(likeliest(input) == nil)
    }

    @Test func aShortWordCanStillBeDecodedOnRequest() {
        let found = Decoding.all(of: "test")
        #expect(found.map(\.coding) == [.base64])
        #expect(found.first?.text == nil)
    }

    @Test func aJWTShowsItsClaimsAndDates() throws {
        let header = try #require(TextCoding.base64URL.encode(#"{"alg":"HS256"}"#))
        let payload = try #require(TextCoding.base64URL.encode(#"{"sub":"123","exp":0}"#))
        let found = try #require(likeliest("Bearer \(header).\(payload).c2ln"))
        let text = try #require(found.text)

        #expect(found.coding == .jwt)
        #expect(text.contains(#""alg" : "HS256""#))
        #expect(text.contains(#""sub" : "123""#))
        #expect(text.contains("exp  1970-01-01 00:00:00Z"))
        #expect(text.contains("signature was not checked"))
    }

    @Test(arguments: TextCoding.forEncoding)
    func encodingCanBeDecodedAgain(coding: TextCoding) throws {
        let text = "Ünïcode & spaces / 😀?"
        let encoded = try #require(coding.encode(text))
        let decoded = Decoding.all(of: encoded).first { $0.text == text }
        #expect(decoded != nil)
    }

    private let pacific = TimeZone(secondsFromGMT: -8 * 3600)!

    @Test(arguments: [
        ("1767225600", "2025-12-31 16:00:00-08:00", "2026-01-01 00:00:00Z"),
        ("1767225600123", "2025-12-31 16:00:00.123-08:00", "2026-01-01 00:00:00.123Z"),
        (" 0\n", "1969-12-31 16:00:00-08:00", "1970-01-01 00:00:00Z"),
    ])
    func aNumberIsATimestamp(input: String, local: String, utc: String) {
        let found = Decoding.all(of: input, timeZone: pacific)

        #expect(found.prefix(2).map(\.coding) == [.localDate, .utcDate])
        #expect(found.prefix(2).map(\.text) == [local, utc])
        #expect(Decoding.likeliest(of: found, for: input)?.coding == .localDate)
    }

    @Test(arguments: ["123456789012345", "12.5", "-5", "12 34"])
    func otherNumbersAreNotTimestamps(input: String) {
        #expect(!Decoding.all(of: input).contains { $0.coding == .utcDate })
    }

    @Test(arguments: [
        ("2026-01-01 00:00:00Z", "1767225600"),
        ("2026-01-01T00:00:00.250Z", "1767225600"),
        ("2025-12-31 16:00:00-08:00", "1767225600"),
        ("2026-01-01T01:00+0100", "1767225600"),
        ("2025-12-31 16:00", "1767225600"),
        ("2025-12-31", "1767168000"),
    ])
    func aDateConvertsToSeconds(input: String, expected: String) {
        #expect(TextCoding.epochSeconds.encode(input, timeZone: pacific) == expected)
    }

    @Test func aDateIsNotReadAsHex() {
        #expect(Decoding.all(of: "2026-12-02 15:30:00").isEmpty)
    }

    @Test(arguments: [
        ("2026-01-01 00:00:00Z", "1767225600"),
        ("2026-01-01 00:00:00.123Z", "1767225600123"),
        ("2026-01-01 00:00:00.000Z", "1767225600000"),
    ])
    func aFractionOfASecondGivesMilliseconds(input: String, expected: String) {
        #expect(TextCoding.conversion(for: input)?.encode(input) == expected)
    }

    @Test(arguments: ["2026-13-01", "2026-02-30", "2026-01-01 25:00", "tomorrow", "1767225600"])
    func otherTextIsNotADate(input: String) {
        #expect(TextCoding.epochSeconds.encode(input) == nil)
    }

    @Test func jsonIsLaidOutWithoutChangingItsContent() {
        let input = #"{"b":1.50,"a":[true,null,"x, {y}: \" z"],"empty":{},"id":12345678901234567890}"#
        let found = likeliest(input)

        #expect(found?.coding == .json)
        #expect(found?.text == #"""
        {
          "b": 1.50,
          "a": [
            true,
            null,
            "x, {y}: \" z"
          ],
          "empty": {},
          "id": 12345678901234567890
        }
        """#)
        #expect(TextCoding.conversion(for: found!.text!) == .minifiedJSON)
        #expect(TextCoding.minifiedJSON.encode(found!.text!) == input)
    }

    @Test(arguments: ["{a: 1}", "[1,]", "\"text\"", "42", "{"])
    func otherTextIsNotJSON(input: String) {
        #expect(!Decoding.all(of: input).contains { $0.coding == .json })
        #expect(TextCoding.minifiedJSON.encode(input) == nil)
    }

    @Test(arguments: ["500", "0x1F4", "0o764", "0b1_1111_0100"])
    func aNumberIsShownInEveryBase(input: String) {
        let found = Decoding.all(of: input).first { $0.coding == .numberBases }
        #expect(found?.text == "Decimal  500\nHex      0x1f4\nOctal    0o764\nBinary   0b111110100")
    }

    @Test func aPrefixedNumberComesFirstAndADateStaysAheadOfBases() {
        #expect(likeliest("0x41")?.coding == .numberBases)
        #expect(Decoding.all(of: "1767225600").map(\.coding) == [.localDate, .utcDate, .numberBases, .hex])
    }

    @Test(arguments: ["ff", "-5", "0x", "0x+1", "18446744073709551616", "0b2"])
    func otherTextIsNotANumber(input: String) {
        #expect(!Decoding.all(of: input).contains { $0.coding == .numberBases })
    }

    @Test func hexdumpShowsOffsetsBytesAndASCII() {
        let dump = Hexdump.text(of: Data("0123456789abcdefA\n".utf8))
        #expect(dump == """
        00000000  30 31 32 33 34 35 36 37  38 39 61 62 63 64 65 66  |0123456789abcdef|
        00000010  41 0a                                             |A.|
        """)
    }

    @Test func aLongHexdumpIsCut() {
        let dump = Hexdump.text(of: Data(repeating: 0, count: 40), limit: 16)
        #expect(dump.hasSuffix("… 24 more bytes not shown"))
    }
}
