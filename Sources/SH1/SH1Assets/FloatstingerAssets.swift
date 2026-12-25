import Foundation

/// The model, motions and tables of the Floatstinger, the moth of the roof in MAP4_S05.
package struct FloatstingerAssets: Sendable {
    /// Offsets in MAP4_S05.BIN.
    private enum Offset {
        /// Update function by character ID, 15.
        static let update = 0x1d4
        static let blocks = 0xe248
        static let bentJoints = 0xe284
        static let spitDelay = 0xe298
        static let wingRate = 0xe29c
        static let tracks = 0xe2a0
        static let sting = 0xe45c
        static let mouth = 0xe46c
        static let bends = 0xe474
        static let hullJoints = 0xe494
        static let hullPoints = 0xe498
        static let end = 0xe4b0
    }

    /// A point that moves with a joint.
    package struct Socket: Equatable, Sendable {
        package let joint: Int
        /// Native Q8.
        package let point: SIMD3<Int>
    }

    /// A part of the roof that the moth flies around. s_func_800D4458
    package struct Block: Equatable, Sendable {
        /// Native X and Z, Q12.
        package let low, high: SIMD2<Int>
        /// Native height, Q12. The moth passes over it.
        package let top: Int
    }

    /// How a hit bends one joint at most.
    package struct Bend: Equatable, Sendable {
        package enum Axis: Sendable { case x, y, z }

        package let joint: Int
        package let axis: Axis
        /// 4096 units a turn.
        package let angle: Int
    }

    private static let blockCount = 3, bendCount = 15, hullPointCount = 3
    /// The joints of the sting and of the head in func_800D1BF8.
    private static let stingJoint = 5, mouthJoint = 9

    package let model: CharacterModel
    package let tracks: EnemyTracks<FloatstingerMotion>
    /// From the lowest to the highest. D_800D780C
    package let blocks: [Block]
    /// D_800D7848 and D_800D7A38.
    package let bends: [Bend]
    /// The base and the tip of the sting. D_800D7A20
    package let sting: [Socket]
    /// Where the acid comes from. D_800D7A30
    package let mouth: Socket
    /// The top of the tail, the chest and the end of the tail. D_800D7A58 and D_800D7A5C
    package let hull: [Socket]

    init(_ library: Library) throws {
        model = try library.model("MTH")
        let map = try library.file("VIN/MAP4_S05.BIN")
        try map.check(0, Offset.end)
        guard map.u32(Offset.update) == 0x800d_34a8, map.i32(Offset.wingRate) == 13 * 4096 else {
            throw FormatError("Unexpected Floatstinger update in MAP4_S05.")
        }

        func point(_ at: Int) -> SIMD3<Int> { [map.i16(at), map.i16(at + 2), map.i16(at + 4)] }

        tracks = try EnemyTracks(map, at: Offset.tracks, frames: model.frameCount)
        blocks = (0..<Self.blockCount).map { index in
            let values = (0..<5).map { map.i32(Offset.blocks + index * 20 + $0 * 4) }
            return Block(low: [values[0], values[2]], high: [values[1], values[3]], top: values[4])
        }
        bends = (0..<Self.bendCount).map { index in
            Bend(
                joint: map.u8(Offset.bentJoints + index), axis: index < 3 ? .z : index.isMultiple(of: 2) ? .y : .x,
                angle: map.i16(Offset.bends + index * 2))
        }
        sting = [0, 8].map { Socket(joint: Self.stingJoint, point: point(Offset.sting + $0)) }
        mouth = Socket(joint: Self.mouthJoint, point: point(Offset.mouth))
        hull = (0..<Self.hullPointCount).map {
            Socket(joint: map.u8(Offset.hullJoints + $0), point: point(Offset.hullPoints + $0 * 8))
        }

        let joints = bends.map(\.joint) + (sting + [mouth] + hull).map(\.joint)
        guard joints.allSatisfy({ (1..<model.jointCount).contains($0) }),
            blocks.allSatisfy({ $0.low.x < $0.high.x && $0.low.y < $0.high.y }),
            zip(blocks, blocks.dropFirst()).allSatisfy({ $0.top > $1.top })
        else {
            throw FormatError("Unexpected Floatstinger tables in MAP4_S05.")
        }
    }
}
