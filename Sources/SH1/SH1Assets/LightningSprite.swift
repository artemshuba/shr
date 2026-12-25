import Foundation

/// A small animation of a spark, a flash or a flame, `s_800F3D48_0` in the decompilation.
package struct LightningSprite: Sendable {
    /// One picture of it.
    package struct Frame: Equatable, Sendable {
        package let sheet: LightningSheets.Sheet
        /// Where the picture is on its sheet, in texels.
        package let origin: SIMD2<Int>
        package let size: SIMD2<Int>
        /// The texel that lies on the point of the spark.
        package let anchor: SIMD2<Int>
        /// How many frames of the original it stays after its first one.
        package let rest: Int
    }

    private static let recordSize = 12, longest = 16
    /// What the last record of an animation says: it goes on from another one, or it is over.
    private static let jump = 1, end = 2

    package let frames: [Frame]
    /// Whether the first picture follows the last one.
    package let loops: Bool

    init(_ map: Data, at start: Int) throws {
        var frames = [Frame](), loops = false
        for index in 0..<Self.longest {
            let record = start + index * Self.recordSize
            try map.check(record, Self.recordSize)
            let kind = map.u32(record + 8)
            if kind == Self.end { break }
            if kind == Self.jump {
                guard map.u32(record + 4) - MapEvent.overlayBase == start else {
                    throw FormatError("Unexpected loop of a spark in MAP7_S03.")
                }

                loops = true
                break
            }

            let picture = map.u32(record + 4) - MapEvent.overlayBase
            try map.check(picture, 16)
            let values = (0..<8).map { map.u16(picture + $0 * 2) }
            guard let sheet = LightningSheets.Sheet(page: values[4]) else {
                throw FormatError("Unexpected texture page of a spark in MAP7_S03.")
            }

            frames.append(
                Frame(
                    sheet: sheet, origin: [values[0], values[1]], size: [values[2], values[3]],
                    anchor: [values[6], values[7]], rest: map.i32(record)))
        }
        guard !frames.isEmpty, frames.count < Self.longest else {
            throw FormatError("Unexpected animation of a spark in MAP7_S03.")
        }

        self.frames = frames
        self.loops = loops
    }
}
