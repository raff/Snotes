import Foundation

/// Which programs a filter needs, so that one brought from another Mac can be
/// checked. A guess from the text of the command, good enough for a warning:
/// the shell is never asked to run any of it.
extension FilterRunner {
    /// The programs among those the commands name that the shell cannot find.
    public static func missingPrograms(in commands: [String], path: String) async throws -> Set<String> {
        let names = Set(commands.flatMap(programs))
        guard !names.isEmpty else { return [] }
        // The names are the input, never part of the script.
        let script = """
            while IFS= read -r name; do
              case $name in "~/"*) file=$HOME/${name#??} ;; *) file=$name ;; esac
              command -v -- "$file" >/dev/null 2>&1 || printf '%s\\n' "$name"
            done
            """
        let output = try await run(script, on: names.joined(separator: "\n") + "\n", path: path)
        return Set(output.split(separator: "\n").map(String.init))
    }

    /// The words of `command` that are in the place of a program's name. Those
    /// that only the shell could work out, such as `$EDITOR`, are left out.
    public static func programs(in command: String) -> [String] {
        // Words that are followed by a command rather than arguments.
        let leading: Set<String> = ["!", "{", "}", "if", "then", "elif", "else", "fi", "while", "until", "do", "done", "time", "exec"]
        var programs: [String] = []
        var word = ""
        var hasWord = false
        var isUnknown = false
        var expectsProgram = true
        var isRedirectTarget = false
        var quote: Character?
        var characters = command[...]

        func endWord() {
            defer {
                word = ""
                hasWord = false
                isUnknown = false
            }
            guard hasWord else { return }
            if isRedirectTarget {
                isRedirectTarget = false
                return
            }
            guard expectsProgram, !leading.contains(word) else { return }
            // An assignment before the command, as in "LC_ALL=C sort".
            if word.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_]*=.*/) != nil { return }
            expectsProgram = false
            // What follows these is not a command.
            if word == "for" || word == "case" { return }
            if !isUnknown, !word.isEmpty { programs.append(word) }
        }

        while let character = characters.popFirst() {
            if let open = quote {
                if character == open {
                    quote = nil
                } else {
                    if open == "\"", character == "$" || character == "`" { isUnknown = true }
                    word.append(character)
                }
                continue
            }
            switch character {
            case "'", "\"":
                quote = character
                hasWord = true
            case "\\":
                if let next = characters.popFirst(), next != "\n" {
                    word.append(next)
                    hasWord = true
                }
            case " ", "\t":
                endWord()
            case "|", ";", "&", "(", ")", "\n":
                endWord()
                expectsProgram = true
                isRedirectTarget = false
            case "<", ">":
                // The 2 of "2>" belongs to the redirection.
                if word.allSatisfy(\.isNumber) { (word, hasWord) = ("", false) }
                endWord()
                // The rest of ">>", "<<", ">&" and ">|".
                while let next = characters.first, "<>&|".contains(next) { characters.removeFirst() }
                isRedirectTarget = true
            case "#" where !hasWord:
                characters = characters.drop { $0 != "\n" }
            default:
                if "$`*?".contains(character) { isUnknown = true }
                word.append(character)
                hasWord = true
            }
        }
        endWord()
        // Case patterns and here documents would be taken for commands.
        if command.contains("<<") || command.contains(/\bcase\b/) { return Array(programs.prefix(1)) }
        return programs
    }
}
