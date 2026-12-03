import Foundation

extension String {
    /// A guess at whether this text is Markdown. One unmistakable construct is
    /// enough; those that also turn up in ordinary text or code take two kinds.
    // ponytail: pattern counting, so YAML with comments and lists passes;
    // parse the text if wrong guesses become a nuisance.
    public var looksLikeMarkdown: Bool {
        // A script, whose comments would pass for headings.
        guard !hasPrefix("#!") else { return false }
        func has(_ pattern: String) -> Bool {
            range(of: "(?m)" + pattern, options: .regularExpression) != nil
        }
        let strong = [
            #"^ {0,3}```"#,                          // fenced code
            #"^#{2,6} \S"#,                          // subheading
            #"\[[^\]\n]+\]\((https?://|#)[^)\s]*\)"#, // link
            #"^\|?[ \t]*:?-{3,}:?[ \t]*\|"#,         // table rule
            #"^[ \t]*[-*+] \[[ xX]\] "#,             // task list
        ]
        let weak = [
            #"^# \S"#,                               // heading, or a comment
            #"^[ \t]*[-*+] \S"#,                     // bulleted list
            #"^[ \t]*\d+\. \S"#,                     // numbered list
            #"^> "#,                                 // quote
            #"\*\*[^*\s]([^*\n]*[^*\s])?\*\*"#,      // bold
            #"`[^`\n]+`"#,                           // inline code
        ]
        return strong.contains(where: has) || weak.filter(has).count >= 2
    }
}
