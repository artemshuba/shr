import Foundation

/// A page of the map messages that turns on its own.
package struct StoryMessage: Sendable {
    package let text: String
    package let duration: Double
    package let endsGroup: Bool
    /// Whether the whole page shows at once instead of being typed.
    package let isInstant: Bool
    /// Whether a press turns the page once all of it shows.
    package var isSkippable = false

    private static let instantCode = "{D}", timerCode = "{J0(", skippableTimerCode = "{J1(", endCode = "{E}"

    /// Untimed pages from an index through the one that ends with {E}.
    static func pages(from id: Int, in messages: MapMessages) throws -> [String] {
        let longestGroup = 4
        let first = messages[id]
        var pages = [String]()
        for place in first..<first + longestGroup {
            var text = try messages.text(at: place).replacingOccurrences(of: "\t", with: "")
            let isLast = text.hasSuffix(endCode)
            if isLast { text.removeLast(endCode.count) }
            guard !text.contains("{") else { throw FormatError("Unsupported control code in message \(id).") }
            pages.append(text)
            if isLast { return pages }
        }
        throw FormatError("Unterminated message \(id).")
    }

    /// Pages that turn on their own.
    static func timed(_ ids: ClosedRange<Int>, in messages: MapMessages) throws -> [Self] {
        try ids.map { id in
            var code = try messages.text(at: messages[id]).replacingOccurrences(of: "\t", with: "")
            let isInstant = code.hasPrefix(instantCode)
            if isInstant { code.removeFirst(instantCode.count) }
            let isSkippable = code.hasPrefix(skippableTimerCode)
            guard isSkippable || code.hasPrefix(timerCode), let close = code.range(of: ")}"),
                let seconds = Double(code[..<close.lowerBound].dropFirst(timerCode.count)),
                seconds >= 1.0 / 4096, seconds <= Double(Int32.max) / 4096
            else { throw FormatError("Invalid timed message \(id).") }

            var text = String(code[close.upperBound...])
            let endsGroup = text.hasSuffix(endCode)
            if endsGroup { text.removeLast(endCode.count) }
            return Self(
                text: text, duration: seconds, endsGroup: endsGroup, isInstant: isInstant, isSkippable: isSkippable)
        }
    }
}
