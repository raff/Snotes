import Foundation
import Testing
@testable import SnotesCore

struct TextFileFormatTests {
    @Test(arguments: [
        "", "plain\ntext\n", "windows\r\nlines\r\n", "mixed\r\nlines\n",
        "old\rmac\r", "\u{FEFF}with mark\r\n", "accénts, 漢字 and 🙂",
    ])
    func roundTripsUnchanged(original: String) throws {
        let data = Data(original.utf8)
        let decoded = try #require(TextFileFormat.decode(data))

        #expect(decoded.format.encode(decoded.text) == data)
    }

    @Test func editsKeepCRLF() throws {
        let decoded = try #require(TextFileFormat.decode(Data("a\r\nb".utf8)))
        #expect(decoded.text.unicodeScalars.elementsEqual("a\nb".unicodeScalars))

        // A typed newline and a pasted CRLF both end up as one CRLF.
        let saved = decoded.format.encode("a\nb\nc\r\nd")

        #expect(saved == Data("a\r\nb\r\nc\r\nd".utf8))
    }

    @Test(arguments: [Data([0x89, 0x50, 0x4E, 0x47, 0x00]), Data([0x61, 0xFF, 0x62])])
    func rejectsWhatIsNotUTF8Text(data: Data) {
        #expect(TextFileFormat.decode(data) == nil)
    }
}
