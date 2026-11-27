import Foundation

struct KeyboardArithmetic {
    private let characters: [Character]
    private var position = 0

    static func evaluateSuffix(_ text: String) -> (expression: String, result: String)? {
        let allowed = Set("0123456789.+-−*/×÷() ")
        let suffix = String(text.suffix(81).reversed().prefix { allowed.contains($0) }.reversed())
        let expression = suffix.trimmingCharacters(in: .whitespaces)
        guard !expression.isEmpty, expression.count <= 80,
            expression.contains(where: { "+-−*/×÷".contains($0) })
        else { return nil }
        var parser = KeyboardArithmetic(characters: Array(expression))
        guard let value = parser.sum(), value.isFinite else { return nil }
        parser.skipSpaces()
        guard parser.position == parser.characters.count else { return nil }
        let result =
            value == 0
            ? "0" : String(format: "%.10g", locale: Locale(identifier: "en_US_POSIX"), value)
        return (expression, result)
    }

    private mutating func skipSpaces() {
        while position < characters.count, characters[position] == " " { position += 1 }
    }

    private mutating func take(_ options: String) -> Character? {
        skipSpaces()
        guard position < characters.count, options.contains(characters[position]) else {
            return nil
        }
        let character = characters[position]
        position += 1
        return character
    }

    private mutating func sum() -> Double? {
        guard var value = product() else { return nil }
        while let operation = take("+-−") {
            guard let next = product() else { return nil }
            value = operation == "+" ? value + next : value - next
        }
        return value
    }

    private mutating func product() -> Double? {
        guard var value = atom() else { return nil }
        while let operation = take("*/×÷") {
            guard let next = atom() else { return nil }
            if operation == "/" || operation == "÷" {
                guard next != 0 else { return nil }
                value /= next
            } else {
                value *= next
            }
        }
        return value
    }

    private mutating func atom() -> Double? {
        if let sign = take("+-−") {
            guard let value = atom() else { return nil }
            return sign == "+" ? value : -value
        }
        if take("(") != nil {
            guard let value = sum(), take(")") != nil else { return nil }
            return value
        }
        skipSpaces()
        let start = position
        while position < characters.count,
            characters[position].isNumber || characters[position] == "."
        {
            position += 1
        }
        guard position > start else { return nil }
        return Double(String(characters[start..<position]))
    }
}
