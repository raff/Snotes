import Foundation
import Testing
@testable import SnotesCore

struct MarkdownTaskTests {
    private func toggled(_ text: String, line: Int) -> String? {
        text.taskToggle(onLine: line).map {
            (text as NSString).replacingCharacters(in: $0.range, with: $0.replacement)
        }
    }

    @Test func checksAndUnchecks() {
        #expect(toggled("- [ ] a", line: 0) == "- [x] a")
        #expect(toggled("- [x] a", line: 0) == "- [ ] a")
        #expect(toggled("* [X] a", line: 0) == "* [ ] a")
    }

    @Test func findsTheLineWhateverEndsLines() {
        #expect(toggled("é 🙂\n\n- [ ] a\n- [ ] b", line: 3) == "é 🙂\n\n- [ ] a\n- [x] b")
        #expect(toggled("a\r\n- [ ] b\r\n", line: 1) == "a\r\n- [x] b\r\n")
        #expect(toggled("a\r- [ ] b", line: 1) == "a\r- [x] b")
        #expect(toggled("a\u{2028}b\n- [ ] c", line: 1) == "a\u{2028}b\n- [x] c")
    }

    @Test func nestedQuotedAndNumbered() {
        #expect(toggled("    - [ ] a", line: 0) == "    - [x] a")
        #expect(toggled("> - [ ] a", line: 0) == "> - [x] a")
        #expect(toggled("12. [ ] a", line: 0) == "12. [x] a")
        #expect(toggled("- - [ ] a", line: 0) == "- - [x] a")
    }

    @Test func leavesOtherLinesAlone() {
        #expect(toggled("[ ] a", line: 0) == nil)
        #expect(toggled("- a [ ] b", line: 0) == nil)
        #expect(toggled("- [y] a", line: 0) == nil)
        #expect(toggled("- [ ] a", line: 1) == nil)
        #expect(toggled("", line: 0) == nil)
    }
}
