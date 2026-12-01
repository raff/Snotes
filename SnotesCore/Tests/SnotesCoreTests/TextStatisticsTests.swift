import Foundation
import Testing

@testable import SnotesCore

struct TextPositionTests {
    private func position(_ offset: Int, in text: String) -> [Int] {
        let position = TextPosition(at: offset, in: text as NSString)
        return [position.line, position.column]
    }

    @Test func startsAtLineOneColumnOne() {
        #expect(position(0, in: "") == [1, 1])
        #expect(position(0, in: "abc") == [1, 1])
    }

    @Test func countsLinesAndColumns() {
        let text = "one\ntwo\n\nfour"
        #expect(position(3, in: text) == [1, 4])
        #expect(position(4, in: text) == [2, 1])
        #expect(position(8, in: text) == [3, 1])
        #expect(position(13, in: text) == [4, 5])
    }

    @Test func treatsEveryKindOfLineBreakAsOne() {
        #expect(position(3, in: "a\r\nb") == [2, 1])
        #expect(position(2, in: "a\rb") == [2, 1])
        #expect(position(4, in: "a\r\rb") == [2 + 1, 2])
        #expect(position(2, in: "a\u{2028}b") == [2, 1])
        #expect(position(2, in: "a\u{2029}b") == [2, 1])
    }

    @Test func countsComposedCharactersAsOneColumn() {
        // An emoji of two UTF-16 units, then an accent applied to a letter.
        let text = "🍌e\u{301}x"
        #expect(position(2, in: text) == [1, 2])
        #expect(position(4, in: text) == [1, 3])
    }

    @Test func countsATabAsOneColumn() {
        #expect(position(2, in: "\t\tx") == [1, 3])
    }

    @Test func handlesTextLongerThanOneBlock() {
        let text = String(repeating: "a", count: 4095) + "\r\n" + String(repeating: "b\n", count: 5000)
        #expect(position(4097, in: text) == [2, 1])
        #expect(position((text as NSString).length, in: text) == [5002, 1])
    }

    @Test func keepsOffsetsInsideTheText() {
        #expect(position(-3, in: "ab") == [1, 1])
        #expect(position(99, in: "ab") == [1, 3])
    }
}

struct TextCountsTests {
    @Test func countsNothingInEmptyText() {
        #expect(TextCounts(of: "").characters == 0)
        #expect(TextCounts(of: "").words == 0)
    }

    @Test func countsCharactersAsSeen() {
        #expect(TextCounts(of: "a b\nc").characters == 5)
        #expect(TextCounts(of: "🍌e\u{301}").characters == 2)
    }

    @Test func countsWordsWithoutPunctuation() {
        #expect(TextCounts(of: "Hello, world!\nIt's  here -- now.").words == 5)
        #expect(TextCounts(of: " \n\t… ").words == 0)
    }
}
