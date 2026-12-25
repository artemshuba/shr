import Foundation

/// ratan2 of the original's math library, to the last bit. It looks the angle up in a table of BODYPROG.BIN.
package struct AngleTable: Sendable {
    /// At 0x800AFBFC, the angles whose tangent is 0 to 1 in steps of 1/1024.
    private static let start = 0x8a56c, count = 1025
    /// The last angle, an eighth of a turn.
    private static let eighth = 512

    private let angles: [Int]

    init(_ library: Library) throws {
        let program = SoundCatalog.decode(try library.file("1ST/BODYPROG.BIN"))
        try program.check(Self.start, Self.count * 2)
        angles = (0..<Self.count).map { Int(program.i16(Self.start + $0 * 2)) }
        guard angles.first == 0, angles.last == Self.eighth else {
            throw FormatError("Unexpected angle table in BODYPROG.")
        }
    }

    /// The angle from Z to X in 1/4096 of a turn.
    package func callAsFunction(_ x: Int, _ z: Int) -> Int {
        let side = abs(x), front = abs(z)
        guard side + front > 0 else { return 0 }

        let turn = side < front ? angles[(side << 10) / front] : 1024 - angles[(front << 10) / side]
        let half = z < 0 ? 2048 - turn : turn
        return x < 0 ? -half : half
    }
}
