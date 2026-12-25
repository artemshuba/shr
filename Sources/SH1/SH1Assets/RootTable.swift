import Foundation

/// SquareRoot12 of the original's math library, to the last bit.
///
/// The squares of distances overflow beyond 11 m. The original then takes the root of a negative number and reads what
/// lies before its table. This does the same.
package struct RootTable: Sendable {
    /// At 0x800AF5BC in BODYPROG.BIN, the roots of 64/64 to 255/64. The decompilation has no name for it.
    private static let start = 0x89f2c, count = 192
    /// How many halfwords before the table a negative number can reach.
    private static let reach = 320
    /// The table begins with the root of this number, and has the roots of numbers of 8 bits.
    private static let first = 64, bits = 24

    private let roots: [Int]

    init(_ library: Library) throws {
        let program = library.program.data, start = Self.start - Self.reach * 2
        try program.check(start, (Self.reach + Self.count) * 2)
        roots = (0..<Self.reach + Self.count).map { Int(program.i16(start + $0 * 2)) }
        guard roots[Self.reach] == 4096, roots.last == 8175 else {
            throw FormatError("Unexpected root table in BODYPROG.")
        }
    }

    /// - Parameter number: Q12. Only its low 32 bits count.
    package func callAsFunction(_ number: Int) -> Int {
        let number = Int32(truncatingIfNeeded: number)
        let sign = (number < 0 ? ~number : number).leadingZeroBitCount
        guard sign < 32 else { return 0 }

        let even = sign & ~1, half = (19 - even) >> 1
        let root = roots[Int(number << (even - Self.bits)) - Self.first + Self.reach]
        return Int(Int32(truncatingIfNeeded: root) << half)
    }

    /// Q12_SQUARE, the square of a Q12 number in 32 bits.
    package static func square(_ value: Int) -> Int {
        let value = Int32(truncatingIfNeeded: value)
        return Int((value &* value) >> 12)
    }
}
