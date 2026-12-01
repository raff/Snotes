import Foundation

/// The byte-level conventions of a text file, kept so that saving a note does
/// not change them.
struct TextFileFormat: Equatable {
    var hasByteOrderMark = false
    var usesCRLF = false

    private static let byteOrderMark = Data([0xEF, 0xBB, 0xBF])

    /// Returns nil unless `data` is UTF-8 text.
    static func decode(_ data: Data) -> (text: String, format: TextFileFormat)? {
        var format = TextFileFormat()
        format.hasByteOrderMark = data.starts(with: byteOrderMark)
        let body = Data(data.dropFirst(format.hasByteOrderMark ? byteOrderMark.count : 0))
        guard !body.contains(0) else { return nil }

        // Decoding replaces invalid bytes, so a failed round trip means the
        // input was not UTF-8.
        var text = String(decoding: body, as: UTF8.self)
        guard Data(text.utf8) == body else { return nil }

        // Convert line endings only when every one of them is CRLF; a mixed
        // file is left exactly as it is.
        var previous: UInt8 = 0
        var pairs = 0, returns = 0, feeds = 0
        for byte in body {
            if byte == 0x0D { returns += 1 }
            if byte == 0x0A {
                feeds += 1
                if previous == 0x0D { pairs += 1 }
            }
            previous = byte
        }
        format.usesCRLF = feeds > 0 && pairs == feeds && returns == feeds
        if format.usesCRLF {
            text = text.replacingOccurrences(of: "\r\n", with: "\n", options: .literal)
        }
        return (text, format)
    }

    func encode(_ text: String) -> Data {
        var text = text
        if usesCRLF {
            text = text
                .replacingOccurrences(of: "\r\n", with: "\n", options: .literal)
                .replacingOccurrences(of: "\n", with: "\r\n", options: .literal)
        }
        var data = hasByteOrderMark ? Self.byteOrderMark : Data()
        data.append(contentsOf: text.utf8)
        return data
    }
}
