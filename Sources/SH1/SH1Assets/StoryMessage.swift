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

    // SLES-01514 stores absolute PS1 addresses in the message table of a map.
    static func raw(_ id: Int, in overlay: Data) throws -> String {
        let base = MapEvent.overlayBase
        try overlay.check(0x34, 4)
        let table = overlay.u32(0x34) - base
        try overlay.check(table, (id + 1) * 4)
        let offset = overlay.u32(table + id * 4) - base
        try overlay.check(offset, 1)
        let bytes = overlay[offset...].prefix(256)
        guard let end = bytes.firstIndex(of: 0),
            let text = String(data: bytes[..<end], encoding: .ascii)
        else {
            throw FormatError("Invalid map message.")
        }
        return text
    }

    /// Untimed pages from an index through the one that ends with {E}.
    static func pages(from id: Int, in overlay: Data) throws -> [String] {
        let longestGroup = 4
        var pages = [String]()
        for index in id..<id + longestGroup {
            var text = try raw(index, in: overlay).replacingOccurrences(of: "\t", with: "")
            let isLast = text.hasSuffix(endCode)
            if isLast { text.removeLast(endCode.count) }
            guard !text.contains("{") else { throw FormatError("Unsupported control code in message \(index).") }
            pages.append(text)
            if isLast { return pages }
        }
        throw FormatError("Unterminated message \(id).")
    }

    /// Pages that turn on their own.
    static func timed(_ ids: ClosedRange<Int>, in overlay: Data) throws -> [Self] {
        try ids.map { id in
            var code = try raw(id, in: overlay).replacingOccurrences(of: "\t", with: "")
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
