import Foundation

public enum RosterParser {
    /// Reads a typed or pasted roster, one player per line: "12 Jordan Lee", "#12 Jordan Lee",
    /// "12, Jordan Lee", "Jordan Lee" or just "12".
    public static func players(from text: String) -> [Player] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            var rest = Substring(line.trimmingCharacters(in: .whitespaces))
            if rest.first == "#" { rest = rest.dropFirst() }
            let digits = rest.prefix { $0.isASCII && $0.isNumber }
            var number = ""
            // "3rd string guard" is a name; "3 Smith", "3, Smith" and "3" start with a number.
            let after = rest.dropFirst(digits.count).first
            if (1...3).contains(digits.count), after.map({ !$0.isLetter }) ?? true {
                number = String(digits)
                rest = rest.dropFirst(digits.count)
            }
            let name = rest.trimmingCharacters(in: CharacterSet(charactersIn: " \t,.-:;"))
            return number.isEmpty && name.isEmpty ? nil : Player(number: number, name: name)
        }
    }
}
