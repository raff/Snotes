import Testing

@testable import SnotesCore

struct MarkdownGuessTests {
    @Test(arguments: [
        "## Plan\ntext",
        "```\ncode\n```",
        "See [the docs](https://example.com).",
        "| a | b |\n|---|---|\n| 1 | 2 |",
        "- [ ] buy milk",
        "# Title\r\n\r\n- one\r\n- two",
        "Use **make** and run `make test`.",
    ])
    func recognizesMarkdown(_ text: String) {
        #expect(text.looksLikeMarkdown)
    }

    @Test(arguments: [
        "",
        "Just a sentence.",
        "- milk\n- eggs",
        "# a comment\nx = 1",
        "#!/bin/sh\n# one\n- two\n## three",
        "a[i](x) and 2 ** 8 ** 2",
    ])
    func leavesPlainTextAlone(_ text: String) {
        #expect(!text.looksLikeMarkdown)
    }
}
