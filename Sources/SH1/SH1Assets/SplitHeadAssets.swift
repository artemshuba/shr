import Foundation

/// The model, motions and body points of the Split Head, MAP1_S05.
package struct SplitHeadAssets: Sendable {
    /// Offsets in MAP1_S05.BIN.
    private enum Offset {
        /// Update function by character ID, 14.
        static let update = 0x1d0
        static let tracks = 0xc600
        static let hull = 0xc808
        static let drool = 0xc828
        static let strands = 0xc958
    }

    /// A point that moves with a joint, Q8.
    package struct Spot: Equatable, Sendable {
        package let joint: Int
        package let offset: SIMD3<Int>

        package init(_ joint: Int, _ offset: SIMD3<Int>) {
            self.joint = joint
            self.offset = offset
        }
    }

    /// A thread of drool between two of the ``droolSpots``.
    package struct Strand: Equatable, Sendable {
        package let from, to: Int
        /// Which of the three pictures of a thread it shows.
        package let picture: Int
    }

    /// The joints of the two halves of the head, 17RHEAD1 to 23LHEAD4.
    package static let jaws = 18...24
    /// SD_Call(4731)
    private static let screamCommand = 4731
    private static let jointCount = 25
    private static let frameCount = 202
    /// The ILM objects of the closed head and of the open one, D_800A9F50 and D_800A9F54.
    private static let closedHead = Set(17...25), openHead = Set(26...34)

    package let model: CharacterModel
    package let tracks: EnemyTracks<SplitHeadMotion>
    /// sharedData_800D5A90, five offsets for the outline of the body. Q8
    package let hull: [SIMD3<Int>]
    /// g_SplitHead_BoneOffsets, the points of the head that drool falls from. The first 22 are on the closed head.
    package let droolSpots: [Spot]
    package let strands: [Strand]
    /// What is heard of Harry once the jaws have closed on him, a WAVE file.
    package let scream: Data

    init(_ library: Library) throws {
        model = try library.model("FAT")
        guard model.jointCount == Self.jointCount, model.frameCount == Self.frameCount else {
            throw FormatError("Unexpected FAT skeleton.")
        }

        scream = try library.voice(command: Self.screamCommand)
        let map = try library.file("VIN/MAP1_S05.BIN")
        try Self.validate(map)
        tracks = try EnemyTracks(map, at: Offset.tracks, frames: model.frameCount)
        hull = (0..<5).map { Self.vector(map, at: Offset.hull + $0 * 6) }
        droolSpots = (0..<38).map { row in
            let at = Offset.drool + row * 8
            return Spot(map.i16(at + 6), Self.vector(map, at: at))
        }
        strands = (0..<6).map { row in
            let at = Offset.strands + row * 6
            return Strand(from: map.i16(at), to: map.i16(at + 2), picture: map.i16(at + 4))
        }
        let spots = droolSpots.indices
        guard droolSpots.allSatisfy({ (17...24).contains($0.joint) }),
            strands.allSatisfy({ spots.contains($0.from) && spots.contains($0.to) && (0...2).contains($0.picture) })
        else {
            throw FormatError("Unexpected Split Head points in MAP1_S05.")
        }
    }

    static func validate(_ map: Data) throws {
        try map.check(0, Offset.strands + 6 * 6)
        guard map.u32(Offset.update) == 0x800d_1608 else {
            throw FormatError("Unexpected Split Head update in MAP1_S05.")
        }
    }

    private static func vector(_ map: Data, at offset: Int) -> SIMD3<Int> {
        [map.i16(offset), map.i16(offset + 2), map.i16(offset + 4)]
    }

    /// WorldGfx_SplitHeadMeshSwap. The closed and the open head are two meshes on the same joints.
    package func characterPose(_ pose: EnemyPose, isOpen: Bool) -> CharacterPose {
        pose.characterPose(showing: isOpen ? Self.openHead : Self.closedHead)
    }
}
