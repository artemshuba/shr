/// Puts the letters of a line next to each other: `Credits_TextDraw`.
struct StaffText {
    /// The codes that a line can have.
    static let codes = 256

    private static let newLine: UInt8 = 10, verticalTab: UInt8 = 11, formFeed: UInt8 = 12, carriageReturn: UInt8 = 13
    /// The letters in rows of ten.
    private static let letters: Range<UInt8> = 33..<133, lettersInRow = 10, letterSize = 24
    /// The letters of the studio stand to the right of the others and below them.
    private static let tallNames: Range<UInt8> = 160..<176, wideNames: Range<UInt8> = 184..<191
    private static let nameSize = 16, nameEdge = 240, nameStart = 128, nameDrop = 4
    /// A code that measures the text up to ``ruleEnd`` codes after it. The widths go to codes of their own.
    private static let rules: Range<UInt8> = 208..<216, ruleEnd: UInt8 = 8
    private static let half = 16, whole = 24, halfBack = 32, wholeBack = 40
    /// The codes from here on hold widths, which have none themselves while a rule measures.
    private static let measures: UInt8 = 224

    /// How far the next letter is from a letter, by its code. Some codes only move it.
    private(set) var widths: [Int]

    /// - Returns: The letters from the middle of the picture on.
    mutating func lay(out text: [UInt8]) -> [StaffRoll.Glyph] {
        var glyphs = [StaffRoll.Glyph](), pen = SIMD2<Int>.zero
        for (index, code) in text.enumerated() {
            // A rule has a width of its own, from before it measures.
            let width = widths[Int(code)]
            Self.glyph(code, at: pen).map { glyphs.append($0) }
            if Self.rules.contains(code) { measure(text[(index + 1)...], rule: code) }

            switch code {
            case Self.newLine: pen = [0, pen.y + Self.letterSize]
            case Self.verticalTab: pen.y += Self.letterSize
            case Self.carriageReturn: pen.x = 0
            case Self.formFeed: pen = .zero
            default: pen.x += width
            }
        }
        return glyphs
    }

    private mutating func measure(_ text: ArraySlice<UInt8>, rule: UInt8) {
        let ends = [rule, rule + Self.ruleEnd, Self.newLine, Self.formFeed, Self.carriageReturn]
        let length = text.prefix { !ends.contains($0) }.filter { $0 < Self.measures }
            .reduce(0) { $0 + widths[Int($1)] }
        let slot = Int(rule)
        widths[slot + Self.half] = length / 2
        widths[slot + Self.halfBack] = -(length / 2)
        widths[slot + Self.whole] = length
        widths[slot + Self.wholeBack] = -length
    }

    private static func glyph(_ code: UInt8, at pen: SIMD2<Int>) -> StaffRoll.Glyph? {
        let lowered = SIMD2(pen.x, pen.y + nameDrop)
        switch code {
        case letters:
            let index = Int(code - letters.lowerBound)
            return StaffRoll.Glyph(
                corner: [index % lettersInRow * letterSize, index / lettersInRow * letterSize], size: letterSize,
                place: pen)
        case tallNames:
            let row = Int(code - tallNames.lowerBound) * nameSize
            return StaffRoll.Glyph(corner: [nameEdge, row], size: nameSize, place: lowered)
        case wideNames:
            let column = nameStart + Int(code - wideNames.lowerBound) * nameSize
            return StaffRoll.Glyph(corner: [column, nameEdge], size: nameSize, place: lowered)
        default: return nil
        }
    }
}
