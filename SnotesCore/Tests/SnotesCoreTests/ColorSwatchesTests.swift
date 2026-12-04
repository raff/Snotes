import Foundation
import Testing

@testable import SnotesCore

struct ColorSwatchesTests {
    private func swatches(version: Int) throws -> Data {
        try PropertyListSerialization.data(
            fromPropertyList: ["$top": ["NSSwatchFileVersion": version]],
            format: .binary,
            options: 0
        )
    }

    @Test func copiesTheFile() throws {
        let folder = try TemporaryDirectory()
        let file = folder.url.appending(path: "Colors/swatches.plist")
        #expect(ColorSwatches.read(from: file) == nil)
        let data = try swatches(version: 6)
        try ColorSwatches.write(data, to: file)
        #expect(ColorSwatches.read(from: file) == data)
    }

    @Test func leavesAloneWhatItDoesNotKnow() throws {
        let folder = try TemporaryDirectory()
        let file = try folder.file("swatches.plist", "kept")
        #expect(ColorSwatches.read(from: file) == nil)
        for data in [try swatches(version: 7), Data("junk".utf8)] {
            #expect(throws: (any Error).self) { try ColorSwatches.write(data, to: file) }
        }
        #expect(try String(contentsOf: file, encoding: .utf8) == "kept")
    }
}
